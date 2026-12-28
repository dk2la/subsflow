import Foundation
import SubsflowCore
import Testing

/// Many made-up histories of two Subscriptions, which the owner may merge.
@Suite struct HistoryTests {
    /// Whatever was found by the time the owner decided something, and whichever device read an email, the result is the same
    /// in the end. A Charge after cancelling gives a warning, and an announcement is never a confirmed Charge.
    ///
    /// The owner decides at times that are given. A Scan can find each email at any time after it arrived.
    @Test(arguments: 0..<100)
    func theResultDependsOnlyOnReceiptsAndDecisions(seed: Int) async throws {
        var random = Seeded(UInt64(seed))
        let history = History(using: &random)
        let atOnce = try await history.outcome(late: 0, using: &random)
        for late in [1, 3, 9] {
            #expect(try await history.outcome(late: late, using: &random) == atOnce, "\(history)")
        }

        let charges = history.emails.filter { !$0.isAnnouncement && $0.item.price.map { $0.amount > 0 } ?? true }
        let days = Set(charges.map { CalendarDay($0.item.date!, in: .gmt) } + [history.firstDay, .on("2026-12-06")])
        for charge in atOnce.charges where charge.status == .confirmed {
            #expect(days.contains(charge.day), "Nothing shows a Charge on \(charge.day). \(history)")
        }

        for email in history.emailsToWarnOf {
            let day = CalendarDay(email.item.date!, in: .gmt)
            #expect(
                atOnce.notices.contains { notice in
                    // Another email about the same Charge may name a day later on.
                    notice.kind == .chargeAfterCancelling(email.item.price!) && abs(day.date.distance(to: notice.day.date)) <= 7 * 86_400
                }, "No warning of the Charge on \(day). \(history)")
        }
    }
}

private struct History: CustomStringConvertible {
    struct SentEmail {
        let id: UInt64
        let arrived: Date
        let item: ReceiptItem
        var mailbox = "owner@example.com"
        var isAnnouncement = false
        /// Whether another device reads another name in it.
        var isReadDifferently = false
    }

    enum Decision {
        case price, interval, cancel, resume, merge
    }

    private(set) var emails: [SentEmail] = []
    private let decisions: [(time: Date, what: Decision)]
    private let startsWithTrial: Bool
    let firstDay: CalendarDay

    init(using random: inout Seeded) {
        func time(_ day: String, _ hour: Int) -> Date { CalendarDay.on(day).date.addingTimeInterval(Double(hour - 12) * 3600) }
        let yearly = RenewalInterval(1, .year)
        startsWithTrial = Int.random(in: 0..<3, using: &random) == 0
        firstDay = .on(startsWithTrial ? "2026-12-20" : "2026-12-05")

        /// The day it names, what it says, and the days on which it may arrive if it isn't that one.
        let own: [(ReceiptItem, [String])] = [
            // One Charge and a second email about it, or a Trial that converts.
            (.receipt("2027-01-05", 12), []), (.receipt("2027-01-07", 12), []),
            (.receipt("2027-02-07", 13), ["2027-01-20", "2027-02-04", "2027-02-06", "2027-02-06"]),
            // The same amount before and after the owner may have cancelled.
            (.receipt("2027-02-08", 13), []), (.receipt("2027-02-12", 13), []),
            (.receipt("2027-02-20", nil, every: yearly), []), (.receipt("2027-02-21", 99, every: yearly), []),
            (.receipt("2027-03-09", 14), ["2027-02-25", "2027-03-08", "2027-03-08"]),
            (.receipt("2027-03-10", 14), []), (.receipt("2027-03-14", 0), []), (.receipt("2027-04-02", isTrial: true), []),
            (.receipt("2027-04-09", 15), []), (.receipt("2027-04-22", 16), ["2027-04-13", "2027-04-21"]),
        ]
        let others: [(ReceiptItem, [String])] = [
            (.receipt("2027-01-06", 8), []), (.receipt("2027-02-06", 7), ["2027-02-01", "2027-02-05"]),
            (.receipt("2027-02-09", 7), []), (.receipt("2027-03-08", 6), []),
        ]
        var id: UInt64 = 10
        for (list, mailbox) in [(own, "owner@example.com"), (others, "work@example.com")] {
            for (item, early) in list {
                id += 1
                guard Int.random(in: 0..<5, using: &random) < 3 else { continue }
                let day = early.randomElement(using: &random) ?? "\(CalendarDay(item.date!, in: .gmt))"
                emails.append(
                    SentEmail(
                        id: id, arrived: time(day, .random(in: 0..<24, using: &random)), item: item, mailbox: mailbox,
                        isAnnouncement: !early.isEmpty, isReadDifferently: Int.random(in: 0..<3, using: &random) == 0))
            }
        }

        var decisions: [(Date, Decision)] = []
        func decide(_ what: Decision, on days: [String]) {
            decisions.append((time(days.randomElement(using: &random)!, .random(in: 0..<24, using: &random)), what))
        }
        if Bool.random(using: &random) { decide(.price, on: ["2027-01-15", "2027-02-05", "2027-03-01"]) }
        if Int.random(in: 0..<3, using: &random) == 0 { decide(.interval, on: ["2027-02-10", "2027-03-12"]) }
        if Bool.random(using: &random) { decide(.merge, on: ["2026-12-28", "2027-01-05", "2027-01-21", "2027-02-06", "2027-02-09"]) }
        if Int.random(in: 0..<4, using: &random) > 0 {
            decide(.cancel, on: ["2027-01-05", "2027-01-06", "2027-02-04", "2027-02-06", "2027-02-08", "2027-02-10", "2027-03-08", "2027-03-10"])
            if Int.random(in: 0..<3, using: &random) == 0 {
                decide(.resume, on: ["2027-03-20"])
                if Bool.random(using: &random) { decide(.cancel, on: ["2027-04-08", "2027-04-10", "2027-04-21"]) }
            }
        }
        self.decisions = decisions.sorted { $0.0 < $1.0 }
    }

    /// Whether the Trial converted on the day the owner had cancelled it.
    private func converts(_ email: SentEmail, after time: Date) -> Bool {
        startsWithTrial && email.item.date == CalendarDay.on("2027-01-05").date && email.arrived > time
            && CalendarDay(time, in: .gmt) == .on("2027-01-05")
    }

    /// Those that show a Charge on a later day than the one the owner cancelled on for good, or the first one of a Trial.
    var emailsToWarnOf: [SentEmail] {
        guard let last = decisions.last(where: { [.cancel, .resume].contains($0.what) }), last.what == .cancel else { return [] }
        // Only what comes after a merge is for both.
        let merged = decisions.first { $0.what == .merge }?.time ?? .distantFuture
        return emails.filter { email in
            !email.isAnnouncement && email.item.price.map { $0.amount > 0 } ?? false && !email.item.isTrial
                && (CalendarDay(email.item.date!, in: .gmt) > CalendarDay(last.time, in: .gmt) || converts(email, after: last.time))
                && (email.mailbox == "owner@example.com" || CalendarDay(email.item.date!, in: .gmt) > CalendarDay(merged, in: .gmt))
        }
    }

    var description: String {
        let sent = emails.map {
            "\($0.arrived) \($0.mailbox) \($0.isAnnouncement ? "announces" : "says") \($0.item.date!) \($0.item.price?.amount ?? -1)\($0.isReadDifferently ? ", two readings" : "")"
        }
        return (["\nTrial: \(startsWithTrial)"] + sent + decisions.map { "\($0.time) \($0.what)" }).joined(separator: "\n")
    }

    struct Outcome: Equatable {
        struct Shown: Equatable {
            let day: CalendarDay
            let kind: Notice.Kind
        }
        var tracked: [String] = []
        var charges: [Charge] = []
        var notices: [Shown] = []
    }

    /// - Parameter late: how many decisions pass at most before a Scan finds an email that has arrived.
    func outcome(late: Int, using random: inout Seeded) async throws -> Outcome {
        let storage = SharedStorage()
        let clock = FakeClock("2026-12-26")
        let core = Subsflow(reader: FakeReader(), storage: storage, now: { clock.now }, timeZone: { .gmt })
        func scan(_ email: SentEmail, as service: String = "Streamly", on device: Int) async throws {
            var item = email.item
            item.service = service
            let reader = FakeReader(.items([item]))
            let core = Subsflow(
                reader: reader, storage: SharedStorage(storage, on: device), now: { clock.now }, timeZone: { .gmt })
            let sent = message(email.id, daysAgo: now.timeIntervalSince(email.arrived) / 86_400)
            try await core.scan(
                FakeMailbox([sent], address: email.mailbox), .between(DateInterval(start: daysAgo(3650), end: daysAgo(-3650))))
        }

        let first = ReceiptItem.receipt("\(firstDay)", isTrial: startsWithTrial)
        try await scan(SentEmail(id: 1, arrived: first.date!, item: first), on: 0)
        try await scan(
            SentEmail(id: 2, arrived: CalendarDay.on("2026-12-06").date, item: .receipt("2026-12-06", 8), mailbox: "work@example.com"),
            on: 0)
        var ids: [UUID] = []
        for finding in try await core.findings() {
            let isOwn = finding.mailbox == "owner@example.com"
            ids.append(
                try await core.confirm(
                    finding.id, as: isOwn ? .streamly() : .streamly(8, next: "2027-01-06"),
                    state: isOwn && startsWithTrial ? .trial : .active).id)
        }

        // An email is read once on each device that reads it, in any order.
        var waiting = emails.flatMap { email in
            (email.isReadDifferently ? ["Streamly", "Streamly Plus"] : ["Streamly"]).enumerated().map { device, name in
                (email: email, name: name, device: device, left: Int.random(in: 0...late, using: &random))
            }
        }.shuffled(using: &random)
        func scan(before time: Date) async throws {
            for index in waiting.indices.reversed() where waiting[index].email.arrived <= time {
                guard waiting[index].left == 0 else {
                    waiting[index].left -= 1
                    continue
                }
                let found = waiting.remove(at: index)
                try await scan(found.email, as: found.name, on: found.device)
            }
        }
        for decision in decisions {
            clock.set(decision.time)
            try await scan(before: decision.time)
            try await decide(decision.what, core, ids)
        }
        clock.set("2027-06-20")
        for index in waiting.indices { waiting[index].left = 0 }
        try await scan(before: clock.now)

        #expect(try await core.findings().isEmpty)
        var outcome = Outcome()
        for subscription in try await core.subscriptions().matching().sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            outcome.tracked.append("\(subscription.details) \(subscription.state)")
            outcome.charges += try await core.charges().of(subscription.id)
        }
        outcome.notices = try await core.notices().map { Outcome.Shown(day: $0.day, kind: $0.kind) }
        return outcome
    }

    /// Decides something about the first Subscription.
    private func decide(_ what: Decision, _ core: Subsflow, _ ids: [UUID]) async throws {
        var details = try #require(try await core.subscriptions()[ids[0]]).details
        switch what {
        case .price:
            details.price = Money(20, "EUR")
            try await core.edit(ids[0], details)
        case .interval:
            details.renewal.interval = RenewalInterval(2, .month)
            try await core.edit(ids[0], details)
        case .cancel: try await core.changeState(of: ids[0], to: .cancelled)
        case .resume: try await core.changeState(of: ids[0], to: .active)
        case .merge:
            var merge = try await core.merge(of: ids[0], ids[1])
            for detail in SubscriptionMerge.Detail.allCases { merge[detail] = .first }
            try await core.merge(merge)
        }
    }
}

/// What two devices that are always in sync keep. Each reads an email itself, as if it hadn't heard of the other's reading.
private struct SharedStorage: Storage {
    private actor Readings {
        private var latestFirst: [(device: Int, email: ScannedEmail)] = []

        func save(_ emails: [ScannedEmail], on device: Int) {
            latestFirst.removeAll { reading in reading.device == device && emails.contains { $0.email == reading.email.email } }
            latestFirst.insert(contentsOf: emails.map { (device, $0) }, at: 0)
        }

        func emails(on device: Int?) -> [[ScannedEmail]] {
            let known = latestFirst.filter { device == nil || $0.device == device }.map(\.email)
            return Array(Dictionary(grouping: known, by: \.email).values)
        }
    }

    private let inner: InMemoryStorage
    private let readings: Readings
    /// Nil for the owner, who sees what both have read.
    private let device: Int?

    init() { (inner, readings, device) = (InMemoryStorage(), Readings(), nil) }

    init(_ other: SharedStorage, on device: Int) { (inner, readings, self.device) = (other.inner, other.readings, device) }

    func scannedEmails() async -> [ScannedEmail] {
        let sources = await subscriptions().flatMap(\.sources)
        return await readings.emails(on: device).compactMap {
            ScannedEmail.counting($0, tracked: Set(sources.map(\.findingID)))
        }
    }
    func save(_ emails: [ScannedEmail]) async { await readings.save(emails, on: device ?? 0) }
    func forgetSenders(of emails: Set<EmailReference>) {}

    func mailboxes() async -> [ConnectedMailbox] { await inner.mailboxes() }
    func connectMailbox(_ address: String, through connection: MailboxConnection) async {
        await inner.connectMailbox(address, through: connection)
    }
    func disconnectMailbox(_ address: String) async { await inner.disconnectMailbox(address) }
    func saveLastScan(of address: String, _ time: Date) async { await inner.saveLastScan(of: address, time) }
    func subscriptions() async -> [Subscription] { await inner.subscriptions() }
    func save(_ subscription: Subscription) async { await inner.save(subscription) }
    func updateSubscription(
        _ id: Subscription.ID, _ change: @Sendable (inout Subscription) throws -> [Charge]
    ) async throws -> Bool { try await inner.updateSubscription(id, change) }
    func deleteSubscription(_ id: Subscription.ID) async -> Bool { await inner.deleteSubscription(id) }
    func charges() async -> [Charge] { await inner.charges() }
    func save(_ charge: Charge) async { await inner.save(charge) }
    func deleteCharges(_ ids: Set<Charge.ID>) async { await inner.deleteCharges(ids) }
    func usageBasedServices() async -> [UsageBasedService] { await inner.usageBasedServices() }
    func save(_ service: UsageBasedService) async { await inner.save(service) }
    func updateUsageBasedService(
        _ id: UsageBasedService.ID, _ change: @Sendable (inout UsageBasedService) -> Void
    ) async -> Bool { await inner.updateUsageBasedService(id, change) }
    func deleteUsageBasedService(_ id: UsageBasedService.ID) async -> Bool { await inner.deleteUsageBasedService(id) }
    func seenNotices() async -> Set<Notice.ID> { await inner.seenNotices() }
    func setSeen(_ isSeen: Bool, _ id: Notice.ID) async { await inner.setSeen(isSeen, id) }
    func dismissedReceipts() async -> [DismissedReceipt] { await inner.dismissedReceipts() }
    func dismiss(_ receipts: [DismissedReceipt]) async { await inner.dismiss(receipts) }
    func restore(_ receipts: [DismissedReceipt]) async { await inner.restore(receipts) }
}

private struct Seeded: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 1 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
