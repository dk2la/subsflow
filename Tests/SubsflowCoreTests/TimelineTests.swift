import Foundation
import SubsflowCore
import Testing

/// What the owner decided and what Receipts say, whichever was known first. Today is 26 December 2026 at first.
@Suite struct TimelineTests {
    private let mail = FakeMail()
    /// One and the same, because it remembers what can be undone.
    private let core: Subsflow
    private let yearly = RenewalInterval(1, .year)

    init() { core = mail.core }

    /// Tracks Streamly at 9.99 EUR from its Receipt of 5 December 2026.
    private func track(
        every interval: RenewalInterval = RenewalInterval(1, .month), next: String = "2027-01-05"
    ) async throws -> UUID {
        try await mail.receive(.receipt("2026-12-05", every: interval))
        let finding = try #require(try await core.findings().first)
        return try await core.confirm(finding.id, as: .streamly(every: interval, next: next)).id
    }

    private func current(_ id: UUID) async throws -> SubsflowCore.Subscription {
        try #require(try await core.subscriptions()[id])
    }

    // MARK: Intervals that Receipts change

    /// None of these is a Charge, so the next one still says something new.
    @Test(arguments: [
        ReceiptItem.receipt("2027-01-19", nil, every: .init(1, .year)),
        .receipt("2027-01-19", 99, every: .init(1, .year), isTrial: true),
        .receipt("2027-01-19", 0, every: .init(1, .year)),
    ])
    func anEmailThatIsNoChargeDoesNotUseUpANewInterval(email: ReceiptItem) async throws {
        let id = try await track()
        mail.clock.set("2027-01-21")
        try await mail.receive(.receipt("2027-01-05"), email, .receipt("2027-01-20", 99, every: yearly))
        let details = try await current(id).details
        #expect(details.price == Money(99, "EUR"))
        #expect(details.renewal.interval == yearly)
        #expect(details.renewal.next == .on("2028-01-20"))
    }

    @Test func anUpgradeOnTheDayOfTheMonthlyChargeCounts() async throws {
        let id = try await track()
        mail.clock.set("2027-01-06")
        try await mail.receive(.receipt("2027-01-05"), .receipt("2027-01-05", 99, every: yearly))
        let details = try await current(id).details
        #expect(details.price == Money(99, "EUR"))
        #expect(details.renewal.interval == yearly)
        #expect(details.renewal.next == .on("2028-01-05"))
        #expect(
            try await mail.history(id).sorted() == [
                "2026-12-05 9.99 EUR confirmed", "2027-01-05 9.99 EUR confirmed", "2027-01-05 99 EUR confirmed",
            ])
    }

    /// The first email about a Charge may leave the interval out.
    @Test func aSecondEmailAboutAChargeCanTellTheNewInterval() async throws {
        let id = try await track()
        mail.clock.set("2027-01-06")
        try await mail.receive(.receipt("2027-01-05", 99, every: nil), .receipt("2027-01-06", 99, every: yearly))
        #expect(try await current(id).details.renewal.next == .on("2028-01-05"))
        #expect(try await mail.history(id).count == 2)
    }

    // MARK: Announcements

    @Test func anAnnouncedRenewalAfterCancellingIsNoWarning() async throws {
        let id = try await track()
        try await mail.receive(.receipt("2027-01-05", 12), on: "2026-12-26")
        mail.clock.set("2026-12-28")
        try await core.changeState(of: id, to: .cancelled)
        mail.clock.set("2027-01-08")
        #expect(try await core.notices().isEmpty)
        #expect(try await mail.history(id).count == 1)
        #expect(try await current(id).state == .ended)
    }

    @Test func anAnnouncementMovesTheRenewal() async throws {
        let id = try await track()
        try await mail.receive(.receipt("2027-01-08"), on: "2026-12-26")
        #expect(try await current(id).details.renewal.next == .on("2027-01-08"))
        mail.clock.set("2027-01-09")
        #expect(try await mail.history(id).first == "2027-01-08 9.99 EUR expected")

        try await mail.receive(.receipt("2027-01-08"))
        #expect(try await mail.history(id).first == "2027-01-08 9.99 EUR confirmed")
        #expect(try await mail.history(id).count == 2)
    }

    @Test func whatTheOwnerDecidesAfterAnAnnouncementWins() async throws {
        let id = try await track()
        try await mail.receive(.receipt("2027-01-08", 12), on: "2026-12-26")
        mail.clock.set("2026-12-28")
        try await core.edit(id, .streamly(20, next: "2027-01-10"))
        #expect(try await current(id).details == .streamly(20, next: "2027-01-10"))
        mail.clock.set("2027-01-11")
        #expect(try await mail.history(id).first == "2027-01-10 20 EUR expected")
        #expect(try await core.notices().isEmpty)
    }

    /// The new price was announced, and the owner has seen it.
    @Test func theReceiptForAnAnnouncedPriceIsNoSecondNotice() async throws {
        let id = try await track()
        try await mail.receive(.receipt("2027-01-05", 12), on: "2026-12-26")
        mail.clock.set("2027-01-06")
        try await core.markSeen(try #require(try await core.notices().first).id)
        try await mail.receive(.receipt("2027-01-05", 12))
        #expect(try await core.notices().isEmpty)
        #expect(try await mail.history(id).first == "2027-01-05 12 EUR confirmed")
    }

    @Test func anAnnouncementIsNoChargeOfAUsageBasedService() async throws {
        try await mail.receive(.receipt("2026-12-05", 3, kind: .usageBased))
        let finding = try #require(try await core.findings().first)
        let id = try await core.confirm(finding.id, as: UsageBasedServiceDetails(name: "Nimbus", category: .work)).id
        try await mail.receive(.receipt("2027-01-05", 4, kind: .usageBased), on: "2026-12-26")
        mail.clock.set("2027-01-10")
        #expect(try await mail.history(id) == ["2026-12-05 3 EUR confirmed"])
    }

    @Test func dismissingAnAnnouncementKeepsARealReceiptFromBeforeItsDay() async throws {
        try await mail.receive(.receipt("2027-01-25"), on: "2026-12-26")
        try await core.dismiss(try #require(try await core.findings().first))
        mail.clock.set("2027-01-24")
        try await mail.receive(.receipt("2027-01-24"))
        #expect(try await core.findings().flatMap(\.receipts).map(\.date) == [CalendarDay.on("2027-01-24").date])
    }

    // MARK: Announcements close to their day

    /// At any time of the day before, for the owner.
    @Test(arguments: [("GMT", 0), ("GMT", 10), ("GMT", 14), ("GMT", 22), ("America/Los_Angeles", 30), ("Asia/Bangkok", 16)])
    func anAnnouncementOnTheDayBeforeIsNoCharge(zone: String, hour: Int) async throws {
        let id = try await track()
        mail.clock.set("2027-01-04", hour: 12)
        try await mail.receive(.receipt("2027-01-05"), on: "2027-01-04", hour: hour, timeZone: zone)
        mail.clock.set("2027-01-04", hour: hour + 1)
        let core = mail.clock.core(mail.storage, timeZone: zone)
        try await core.changeState(of: id, to: .cancelled)
        mail.clock.set("2027-01-08")
        #expect(try await mail.history(id).count == 1)
        #expect(try await core.notices().isEmpty)
        #expect(try await current(id).state == .ended)
    }

    /// It is 5 January at six in the morning in Bangkok, and still the 4th in UTC.
    @Test func aChargeEarlyInTheMorningFarEastIsNoAnnouncement() async throws {
        let id = try await track()
        mail.clock.set("2027-01-04", hour: 5)
        try await mail.clock.core(mail.storage, timeZone: "Asia/Bangkok").changeState(of: id, to: .cancelled)
        mail.clock.set("2027-01-06")
        try await mail.receive(.receipt("2027-01-05"), on: "2027-01-04", hour: 23, timeZone: "Asia/Bangkok")
        #expect(try await mail.history(id).first == "2027-01-05 9.99 EUR confirmed")
        #expect(try await core.notices().count == 1)
    }

    /// Nothing was found for 2027.
    @Test func anAnnouncementMovesTheRenewalAfterOneThatPassed() async throws {
        let id = try await track(every: yearly)
        mail.clock.set("2028-01-02")
        try await mail.receive(.receipt("2028-01-25", every: yearly), on: "2027-12-28")
        #expect(try await current(id).details.renewal.next == .on("2028-01-25"))
        mail.clock.set("2028-01-26")
        #expect(
            try await mail.history(id) == [
                "2028-01-25 9.99 EUR expected", "2027-01-05 9.99 EUR expected", "2026-12-05 9.99 EUR confirmed",
            ])
    }

    @Test func anOlderAnnouncementAddsNoSecondChargeToAConfirmedOne() async throws {
        let id = try await track()
        mail.clock.set("2027-01-10")
        try await core.confirmCharge(try #require(try await core.charges().of(id).first).id)
        try await mail.receive(.receipt("2027-01-08"), on: "2026-12-28")
        #expect(try await mail.history(id) == ["2027-01-05 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        #expect(try await current(id).details.renewal.next == .on("2027-02-08"))
        try await mail.receive(.receipt("2027-01-08"))
        #expect(try await mail.history(id) == ["2027-01-08 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        #expect(try await current(id).details.renewal.next == .on("2027-02-08"))
    }

    /// The owner moved the renewal themselves, so both were taken.
    @Test func aConfirmedChargeIsNotTakenForTheNextRenewal() async throws {
        let id = try await track()
        mail.clock.set("2027-01-06")
        try await core.confirmCharge(try #require(try await core.charges().of(id).first).id)
        try await core.edit(id, .streamly(next: "2027-01-10"))
        mail.clock.set("2027-01-12")
        #expect(try await mail.history(id).prefix(2) == ["2027-01-10 9.99 EUR expected", "2027-01-05 9.99 EUR confirmed"])
    }

    /// The owner keeps the price of the side it was announced for, or of the other one.
    @Test(arguments: [(SubscriptionMerge.Side.first, Decimal(12)), (.second, Decimal(8))])
    func anAnnouncedPriceAndTheChargeAgreeAfterAMerge(kept: SubscriptionMerge.Side, price: Decimal) async throws {
        let a = try await track()
        let b = try await core.add(.streamly(8)).id
        try await mail.receive(.receipt("2027-01-05", 12), on: "2026-12-26")
        let id = try await merge(a, b) { $0[.price] = kept }
        mail.clock.set("2027-01-06")
        #expect(try await mail.history(id).first == "2027-01-05 \(price) EUR expected")
        #expect(try await current(id).details.price == Money(price, "EUR"))
        #expect(try await core.notices().count == (kept == .first ? 1 : 0))
    }

    @Test func anAnnouncedIntervalCountsAfterAMerge() async throws {
        let a = try await track()
        let b = try await core.add(.streamly(8)).id
        try await mail.receive(.receipt("2027-01-05", 99, every: yearly), on: "2026-12-26")
        let id = try await merge(a, b)
        mail.clock.set("2027-01-06")
        #expect(try await current(id).details == .streamly(99, every: yearly, next: "2028-01-05"))
        #expect(try await core.notices().count == 1)
    }

    /// Everything is kept from the first one, unless `choose` says something else.
    private func merge(
        _ a: UUID, _ b: UUID, _ choose: (inout SubscriptionMerge) -> Void = { _ in }
    ) async throws -> UUID {
        var merge = try await core.merge(of: a, b)
        for detail in SubscriptionMerge.Detail.allCases { merge[detail] = .first }
        choose(&merge)
        return try await core.merge(merge).id
    }

    // MARK: Charges around the day of cancelling

    /// Cancelled at noon on 20 January, far from any renewal.
    @Test(arguments: [("GMT", 15), ("GMT", 23), ("America/Los_Angeles", 22), ("Asia/Tokyo", 15)])
    func aChargeLaterOnTheDayOfCancellingWarns(zone: String, hour: Int) async throws {
        let id = try await track()
        mail.clock.set("2027-01-20")
        try await mail.clock.core(mail.storage, timeZone: zone).changeState(of: id, to: .cancelled)
        mail.clock.set("2027-01-21")
        try await mail.receive(.receipt("2027-01-20", 9.99), on: "2027-01-20", hour: hour)
        #expect(try await core.notices().map(\.kind) == [.chargeAfterCancelling(Money(9.99, "EUR"))])
        #expect(try await current(id).details.renewal.next == .on("2027-02-05"))
    }

    /// It is the evening of the 19th in Los Angeles and already the 20th in UTC.
    @Test func aChargeOnTheNextDayWarnsWhereverTheOwnerIs() async throws {
        let id = try await track()
        mail.clock.set("2027-01-20", hour: 4)
        try await mail.clock.core(mail.storage, timeZone: "America/Los_Angeles").changeState(of: id, to: .cancelled)
        mail.clock.set("2027-01-21")
        try await mail.receive(.receipt("2027-01-20"), on: "2027-01-20", hour: 18)
        #expect(try await core.notices().count == 1)
    }

    @Test func aReceiptThatArrivedBeforeCancellingIsNoWarning() async throws {
        let id = try await track()
        mail.clock.set("2027-01-20")
        try await core.changeState(of: id, to: .cancelled)
        try await mail.receive(.receipt("2027-01-20"), on: "2027-01-20", hour: 9)
        #expect(try await core.notices().isEmpty)
    }

    /// The owner cancelled on the day it renewed, and the Receipt came later that day.
    @Test func theRenewalOfTheDayOfCancellingIsPaidForAndNoWarning() async throws {
        let id = try await track()
        mail.clock.set("2027-01-05")
        try await core.changeState(of: id, to: .cancelled)
        mail.clock.set("2027-01-06")
        try await mail.receive(.receipt("2027-01-05"), on: "2027-01-05", hour: 20)
        #expect(try await core.notices().isEmpty)
        #expect(try await current(id).state == .cancelled)
        #expect(try await current(id).details.renewal.next == .on("2027-02-05"))
    }

    /// The next renewal was still to come.
    @Test func anEarlyChargeForTheNextRenewalOnTheDayOfCancellingWarns() async throws {
        let id = try await track()
        mail.clock.set("2027-01-04")
        try await core.changeState(of: id, to: .cancelled)
        try await mail.receive(.receipt("2027-01-04"), on: "2027-01-04", hour: 20)
        #expect(try await core.notices().count == 1)
    }

    /// The owner wasn't paying yet, so nothing was due.
    @Test func aTrialThatConvertsAfterCancellingWarns() async throws {
        try await mail.receive(.receipt("2026-12-26", 100, every: yearly, isTrial: true))
        let finding = try #require(try await core.findings().first)
        let id = try await core.confirm(
            finding.id, as: .streamly(100, every: yearly, next: "2027-01-15"), state: .trial).id
        mail.clock.set("2027-01-15")
        try await core.changeState(of: id, to: .cancelled)
        mail.clock.set("2027-01-16")
        try await mail.receive(.receipt("2027-01-15", 100, every: yearly), on: "2027-01-15", hour: 20)
        #expect(try await core.notices().map(\.kind) == [.chargeAfterCancelling(Money(100, "EUR"))])
        #expect(try await current(id).state == .ended)
    }

    /// The renewal of 5 January was paid, confirmed by the owner, or only expected. They cancel on the 8th.
    @Test(arguments: ["paid", "confirmed", "expected"], [true, false])
    func theSameAmountAfterCancellingIsAnotherCharge(before: String, scannedFirst: Bool) async throws {
        let id = try await track()
        mail.clock.set("2027-01-08")
        if before == "confirmed" { try await core.confirmCharge(try #require(try await core.charges().of(id).first).id) }
        if before == "paid", scannedFirst { try await mail.receive(.receipt("2027-01-05")) }
        try await core.changeState(of: id, to: .cancelled)
        mail.clock.set("2027-01-11")
        try await mail.receive(.receipt("2027-01-10"))
        if before == "paid", !scannedFirst { try await mail.receive(.receipt("2027-01-05")) }

        let paid = before == "expected" ? [] : ["2027-01-05 9.99 EUR confirmed"]
        #expect(
            try await mail.history(id) == ["2027-01-10 9.99 EUR confirmed"] + paid + ["2026-12-05 9.99 EUR confirmed"])
        #expect(try await core.notices().map(\.day) == [.on("2027-01-10")])
        #expect(try await current(id).details.renewal.next == .on("2027-02-05"))
    }

    /// A payment confirmation that comes days later, but says which day it is about.
    @Test func aSecondEmailAboutTheSameChargeDayIsNoWarning() async throws {
        let id = try await track()
        mail.clock.set("2027-01-08")
        try await mail.receive(.receipt("2027-01-05"))
        try await core.changeState(of: id, to: .cancelled)
        mail.clock.set("2027-01-11")
        try await mail.receive(.receipt("2027-01-05"), on: "2027-01-10")
        #expect(try await mail.history(id).count == 2)
        #expect(try await core.notices().isEmpty)
    }

    // MARK: Paid before cancelling

    @Test(arguments: [true, false])
    func aPeriodPaidBeforeCancellingStaysUsable(scannedFirst: Bool) async throws {
        try await mail.receive(.receipt("2026-01-06", every: yearly))
        let finding = try #require(try await core.findings().first)
        let id = try await core.confirm(finding.id, as: .streamly(every: yearly, next: "2027-01-06")).id
        mail.clock.set("2027-01-05")
        if scannedFirst { try await mail.receive(.receipt("2027-01-04", every: yearly)) }
        try await core.changeState(of: id, to: .cancelled)
        if !scannedFirst { try await mail.receive(.receipt("2027-01-04", every: yearly)) }

        mail.clock.set("2027-06-01")
        #expect(try await current(id).state == .cancelled)
        #expect(try await current(id).details.renewal.next == .on("2028-01-06"))
        #expect(try await core.notices().isEmpty)
    }

    // MARK: Ended

    @Test func aTrialAfterItEndedIsShownToTheOwner() async throws {
        let id = try await track()
        try await core.changeState(of: id, to: .cancelled)
        mail.clock.set("2027-02-10")
        try await mail.receive(.receipt("2027-02-09", isTrial: true))
        let notice = try #require(try await core.notices().first)
        #expect(notice.kind == .trialAfterEnding)
        #expect(notice.subscriptionID == id)
        #expect(notice.day == .on("2027-02-09"))
        #expect(try await current(id).state == .ended)
        #expect(try await mail.history(id).count == 1)
        try await core.markSeen(notice.id)
        #expect(try await core.notices().isEmpty)
    }

    // MARK: Intervals the owner changes

    @Test func changingToAShorterIntervalKeepsOldChargesAsTheyWere() async throws {
        let id = try await track()
        mail.clock.set("2027-01-20")
        try await mail.receive(.receipt("2027-01-08"))
        let before = try await mail.history(id)
        #expect(before == ["2027-01-08 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        try await core.edit(id, .streamly(every: .init(1, .week), next: "2027-01-22"))
        #expect(try await mail.history(id) == before)
    }

    @Test func changingToALongerIntervalKeepsOldChargesAsTheyWere() async throws {
        let weekly = RenewalInterval(1, .week)
        let id = try await track(every: weekly, next: "2026-12-12")
        mail.clock.set("2026-12-28")
        try await mail.receive(
            .receipt("2026-12-12", every: weekly), .receipt("2026-12-19", every: weekly),
            .receipt("2026-12-26", every: weekly))
        let before = try await mail.history(id)
        #expect(before.count == 4)
        try await core.edit(id, .streamly(next: "2027-01-26"))
        #expect(try await mail.history(id) == before)
    }

    // MARK: Confirming an expected Charge

    /// An edit saved it at the price known then, and a Receipt from before it showed another one.
    @Test func confirmingAnExpectedChargeSavesTheAmountShown() async throws {
        let id = try await track()
        mail.clock.set("2027-02-10")
        try await core.edit(id, .streamly(20, next: "2027-03-05"))
        try await mail.receive(.receipt("2027-01-05", 12))
        let shown = try #require(try await core.charges().of(id).first)
        #expect(shown.status == .expected)
        #expect(shown.amount == Money(12, "EUR"))

        try await core.confirmCharge(shown.id)
        let confirmed = try #require(try await core.charges().of(id).first)
        #expect((confirmed.day, confirmed.amount) == (shown.day, shown.amount))
        #expect(confirmed.status == .confirmed)
        try await core.undo()
        #expect(try await core.charges().of(id).first == shown)
    }

    // MARK: Merged

    /// As in the merge itself, where a quarter of the interval is allowed.
    @Test func aRenewalExpectedJustBeforeAMergeIsNotExpectedAgain() async throws {
        let a = try await core.add(.streamly(next: "2027-01-05")).id
        let b = try await core.add(.streamly(next: "2027-01-10")).id
        mail.clock.set("2027-01-07")
        var merge = try await core.merge(of: a, b)
        merge[.nextRenewal] = .second
        let id = try await core.merge(merge).id
        mail.clock.set("2027-01-12")
        #expect(try await mail.history(id) == ["2027-01-05 9.99 EUR expected"])
        #expect(try await current(id).details.renewal.next == .on("2027-02-10"))
    }

    // MARK: In general

    /// The owner decides on days that are given, and a Scan can find each Receipt on any day after it arrived.
    @Test(arguments: 0..<60)
    func theResultDependsOnlyOnReceiptsAndDecisions(seed: Int) async throws {
        var random = Seeded(UInt64(seed))
        let receipts: [(arrived: String, item: ReceiptItem)] = [
            ("2027-01-04", .receipt("2027-01-04", 12)), ("2027-01-20", .receipt("2027-02-07", 13)),
            ("2027-02-08", .receipt("2027-02-08", 13)), ("2027-02-20", .receipt("2027-02-20", nil, every: yearly)),
            ("2027-02-21", .receipt("2027-02-21", 99, every: yearly)), ("2027-03-04", .receipt("2027-03-04", 0)),
        ]
        let all: [(day: String, make: @Sendable (Subsflow, UUID) async throws -> Void)] = [
            ("2027-01-10", { try await $0.setReminder(of: $1, to: .daysBefore(2)) }),
            ("2027-01-15", { core, id in
                var details = try #require(try await core.subscriptions()[id]).details
                details.price = Money(20, "EUR")
                try await core.edit(id, details)
            }),
            ("2027-02-10", { core, id in
                var details = try #require(try await core.subscriptions()[id]).details
                details.renewal.interval = RenewalInterval(2, .month)
                try await core.edit(id, details)
            }),
            ("2027-02-22", { try await $0.changeState(of: $1, to: .cancelled) }),
            ("2027-03-10", { try await $0.changeState(of: $1, to: .active) }),
            ("2027-03-12", { try await $0.changeState(of: $1, to: .cancelled) }),
        ]
        let decisions = all.filter { _ in Bool.random(using: &random) }

        /// - Parameter late: how many decisions pass at most before a Scan finds a Receipt that has arrived.
        func outcome(late: Int) async throws -> [String] {
            let mail = FakeMail()
            try await mail.receive(.receipt("2026-12-05"))
            let finding = try #require(try await mail.core.findings().first)
            let id = try await mail.core.confirm(finding.id, as: .streamly()).id
            var waiting = receipts.map { (item: $0, decisionsLeft: Int.random(in: 0...late, using: &random)) }
            for decision in decisions {
                mail.clock.set(decision.day)
                for index in waiting.indices.reversed() where waiting[index].item.arrived <= decision.day {
                    guard waiting[index].decisionsLeft == 0 else {
                        waiting[index].decisionsLeft -= 1
                        continue
                    }
                    let (item, _) = waiting.remove(at: index)
                    try await mail.receive(item.item, on: item.arrived)
                }
                try await decision.make(mail.core, id)
            }
            mail.clock.set("2027-04-20")
            for (item, _) in waiting.shuffled(using: &random) { try await mail.receive(item.item, on: item.arrived) }
            let subscription = try #require(try await mail.core.subscriptions()[id])
            let notices = try await mail.core.notices().map { "\($0.day) \($0.kind)" }
            return ["\(subscription.details) \(subscription.state)"] + (try await mail.history(id)) + notices
        }

        let atOnce = try await outcome(late: 0)
        for late in [1, 3, 9] { #expect(try await outcome(late: late) == atOnce) }
    }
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
