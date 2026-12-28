import Foundation

/// What Receipts say about a Subscription or Usage-based Service, to check before confirming. Details they don't give
/// are nil.
public struct FindingDetails: Hashable, Sendable {
    public let name: String
    /// For a Trial, the regular price it converts to. For a Usage-based Service, the amount of the newest Receipt.
    public let price: Money?
    public let interval: RenewalInterval?
    /// Whether a Receipt was read. Otherwise the owner fills in everything.
    public let wasRead: Bool
    /// `trial` or `active`.
    public let state: SubscriptionState
    /// The day of the Charge that the newest Receipt is for. Nil if it is for none, such as a Trial or an announcement.
    public let chargeDay: CalendarDay?
    /// The day of the newest Receipt. A later day than today is a renewal it announces.
    private var day: CalendarDay
    private let today: CalendarDay

    init(_ finding: Finding, today: CalendarDay, timeZone: TimeZone) {
        // Newest first, so a detail that the newest Receipt leaves out comes from the one before.
        let items = finding.receipts.map(\.item)
        name = finding.service
        wasRead = true
        price = finding.kind == .usageBased ? finding.latest.item.price : items.lazy.compactMap(\.price).first
        interval = items.lazy.compactMap(\.renewal).first
        state = finding.latest.item.isTrial ? .trial : .active
        day = finding.latest.day(in: timeZone)
        chargeDay = state == .trial || finding.latest.isAnnouncement || day > today ? nil : day
        self.today = today
    }

    /// For a Receipt that couldn't be read, which says nothing but its day.
    init(_ receipt: UnreadableReceipt, today: CalendarDay, timeZone: TimeZone) {
        (name, price, interval, wasRead, state) = ("", nil, nil, false, .active)
        day = CalendarDay(receipt.date, in: timeZone)
        chargeDay = day
        self.today = today
    }

    /// Whether a Usage-based Service can be confirmed without an amount, because the Receipt was read and shows none.
    public var canLeaveOutAmount: Bool { wasRead && (price?.amount ?? 0) <= 0 }

    /// Reads a currency the owner typed. What the Receipts gave is right as it is, even if it is no currency in use. Nil if
    /// it can't be accepted.
    public func currency(typed text: String) -> String? {
        text == price?.currency ? text : Money.currency(typed: text)
    }

    /// The same if the Charge was on another day.
    public func charged(on day: CalendarDay) -> FindingDetails {
        var details = self
        details.day = day
        return details
    }

    /// When it renews next, if the Receipts say enough.
    public var renewal: RenewalSchedule? { interval.flatMap(renewal(every:)) }

    /// When it renews next at another interval: never in the past, however old the Receipts are. Nil if that
    /// can't be known, as for the end of most Trials.
    public func renewal(every interval: RenewalInterval) -> RenewalSchedule? {
        guard (1...999).contains(interval.count) else { return nil }
        var schedule = RenewalSchedule(every: interval, next: day)
        if day > today { return schedule }
        guard state != .trial else { return nil }
        repeat { schedule.advance() } while schedule.next < today
        return schedule
    }
}

extension Subsflow {
    /// What to suggest when the owner confirms a Finding as a Subscription.
    public func details(of finding: Finding) -> FindingDetails {
        FindingDetails(finding, today: today, timeZone: timeZone())
    }

    /// Starts tracking a Finding as a Subscription, whatever kind it was read as. Its Receipts become confirmed Charges.
    /// The newest one's has the price in `details`, because the owner has checked it. A Trial has no Charges yet.
    /// - Parameters:
    ///   - day: the day of the newest one's Charge, if the owner corrected it.
    ///   - seen: the Finding as the owner saw it. A Receipt found since then counts as a new one.
    @discardableResult
    public func confirm(
        _ id: Finding.ID, as details: SubscriptionDetails, state: SubscriptionState = .active,
        chargedOn day: CalendarDay? = nil, seen: Finding? = nil
    ) async throws -> Subscription {
        let finding = try await finding(id, seen: seen)
        let subscription = try await track(
            finding, as: details, state: state, correcting: finding.latest, chargedOn: day)
        await record(UndoableChange(.confirmedFinding, [subscription.id])) {
            // First, because the item may be gone already.
            try await $0.setConfirmed(false, id)
            try await $0.deleteSubscription(subscription.id)
        }
        return subscription
    }

    /// Doesn't make it undoable, which is up to the caller.
    /// - Parameter corrected: the Receipt that the price in `details` and `day` are for.
    func track(
        _ finding: Finding, as details: SubscriptionDetails, state: SubscriptionState, correcting corrected: Receipt,
        chargedOn day: CalendarDay? = nil
    ) async throws -> Subscription {
        let details = try details.checked(today: today)
        let day = try correctedDay(day, of: corrected)
        var suggested = self.details(of: finding)
        if let day { suggested = suggested.charged(on: day) }
        let source = try await source(
            of: finding, correcting: corrected, to: details.price, on: day, isTrial: state == .trial)
        // What the owner left as it was is only as recent as the Receipts that say so.
        let dates = [source].receipts(in: [finding.id: finding.receipts]).map(\.receipt.occurred)
        let latest = min(dates.max().map { CalendarDay($0, in: .gmt) } ?? decisionDay, decisionDay)
        let subscription = Subscription(
            id: finding.itemID(as: .subscription), details: details, state: state,
            source: source,
            decisions: OwnerDecisions(
                price: details.price == suggested.price ? latest : decisionDay,
                renewal: details.renewal == suggested.renewal ? latest : decisionDay,
                state: state == suggested.state ? latest : decisionDay))
        try await setConfirmed(true, finding.id)
        try await storage.save(subscription)
        return subscription
    }

    /// Starts tracking a Finding as a Usage-based Service, whatever kind it was read as. Its Receipts become confirmed
    /// Charges.
    /// - Parameters:
    ///   - amount: what the newest Receipt is for, if the owner corrected it or filled it in.
    ///   - day: the day of its Charge, if the owner corrected it.
    ///   - seen: the Finding as the owner saw it. A Receipt found since then counts as a new one.
    @discardableResult
    public func confirm(
        _ id: Finding.ID, as details: UsageBasedServiceDetails, amount: Money? = nil,
        chargedOn day: CalendarDay? = nil, seen: Finding? = nil
    ) async throws -> UsageBasedService {
        let finding = try await finding(id, seen: seen)
        let service = try await track(finding, as: details, correcting: finding.latest, to: amount, chargedOn: day)
        await record(UndoableChange(.confirmedFinding, [service.id])) {
            try await $0.setConfirmed(false, id)
            try await $0.deleteUsageBasedService(service.id)
        }
        return service
    }

    /// Doesn't make it undoable, which is up to the caller.
    func track(
        _ finding: Finding, as details: UsageBasedServiceDetails, correcting corrected: Receipt, to amount: Money?,
        chargedOn day: CalendarDay? = nil
    ) async throws -> UsageBasedService {
        if let amount, !(amount.amount > 0) { throw ChargeError.invalid([.amount]) }
        let service = UsageBasedService(
            id: finding.itemID(as: .usageBased), details: try details.checked(),
            source: try await source(
                of: finding, correcting: corrected, to: amount, on: try correctedDay(day, of: corrected)))
        try await setConfirmed(true, finding.id)
        try await storage.save(service)
        return service
    }

    /// - Parameter seen: leaves out the Receipts that aren't in this one.
    func finding(_ id: Finding.ID, seen: Finding? = nil) async throws -> Finding {
        guard var finding = try await findings().first(where: { $0.id == id }) else { throw FindingError.notFound }
        if let seen {
            let emails = Set(seen.receipts.map(\.email))
            finding.receipts.removeAll { !emails.contains($0.email) }
            if finding.receipts.isEmpty { throw FindingError.notFound }
        }
        return finding
    }

    /// Nil if the Receipt has that day already, or is for no Charge.
    private func correctedDay(_ day: CalendarDay?, of receipt: Receipt) throws -> CalendarDay? {
        guard let day, !receipt.item.isTrial, !receipt.isAnnouncement, day != receipt.day(in: timeZone()) else {
            return nil
        }
        if day > today { throw ChargeError.invalid([.day]) }
        return day
    }

    private func source(
        of finding: Finding, correcting corrected: Receipt, to price: Money?, on day: CalendarDay?, isTrial: Bool = false
    ) async throws -> ItemSource {
        var source = finding.source(correcting: corrected, to: price, on: day, isTrial: isTrial)
        source.dismissedUntil = Dismissals(
            try await storage.dismissedReceipts(), among: try await storage.scannedEmails()
        ).newest(of: finding.id)
        return source
    }

    /// Makes what was read about a Finding so far count on every device, or takes that back.
    private func setConfirmed(_ isConfirmed: Bool, _ id: Finding.ID) async throws {
        let emails = try await storage.scannedEmails().filter { email in
            email.confirmed.contains(id) != isConfirmed
                && (!isConfirmed || email.receipts.contains { $0.findingID == id })
        }
        try await storage.save(
            emails.map { email in
                var email = email
                if isConfirmed { email.confirmed.insert(id) } else { email.confirmed.remove(id) }
                return email
            })
    }
}

public enum FindingError: Error, Equatable {
    case notFound
}

extension FindingError: LocalizedError {
    public var errorDescription: String? { "This Finding is no longer waiting for review." }
}
