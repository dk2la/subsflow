import Foundation

/// What Receipts say about a Subscription or Usage-based Service, to check before confirming. Details they don't give
/// are nil.
public struct FindingDetails: Hashable, Sendable {
    public let name: String
    /// For a Trial, the regular price it converts to. For a Usage-based Service, the amount of the newest Receipt.
    public let price: Money?
    public let interval: RenewalInterval?
    /// `trial` or `active`.
    public let state: SubscriptionState
    /// The day of the newest Receipt. A later day than today is a renewal it announces.
    private let day: CalendarDay
    private let today: CalendarDay

    init(_ finding: Finding, today: CalendarDay, timeZone: TimeZone) {
        // Newest first, so a detail that the newest Receipt leaves out comes from the one before.
        let items = finding.receipts.map(\.item)
        name = finding.service
        price = finding.kind == .usageBased ? finding.latest.item.price : items.lazy.compactMap(\.price).first
        interval = items.lazy.compactMap(\.renewal).first
        state = finding.latest.item.isTrial ? .trial : .active
        day = CalendarDay(finding.latest.date, in: timeZone)
        self.today = today
    }

    /// For a Receipt that couldn't be read, which says nothing but its day.
    init(_ receipt: UnreadableReceipt, today: CalendarDay, timeZone: TimeZone) {
        (name, price, interval, state) = ("", nil, nil, .active)
        day = CalendarDay(receipt.date, in: timeZone)
        self.today = today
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

    /// Starts tracking a Finding as a Subscription, whatever kind it was read as, with a confirmed Charge for each of
    /// its Receipts. The newest one's has the price in `details`, because the owner has checked it. A Trial has no
    /// Charges yet.
    @discardableResult
    public func confirm(
        _ id: Finding.ID, as details: SubscriptionDetails, state: SubscriptionState = .active
    ) async throws -> Subscription {
        let finding = try await finding(id)
        let subscription = try await track(finding, as: details, state: state, correcting: finding.latest)
        await record(UndoableChange(.confirmedFinding, [subscription.id])) {
            try await $0.deleteSubscription(subscription.id)
        }
        return subscription
    }

    /// Doesn't make it undoable, which is up to the caller.
    /// - Parameter corrected: the Receipt that the price in `details` is for.
    func track(
        _ finding: Finding, as details: SubscriptionDetails, state: SubscriptionState, correcting corrected: Receipt
    ) async throws -> Subscription {
        let subscription = Subscription(
            id: finding.itemID(as: .subscription), details: try details.checked(today: today), state: state,
            source: finding.source)
        let charges = state == .trial
            ? []
            : charges(of: finding, for: subscription.id, correcting: corrected, to: details.price) { _, _, day in
                Charge.renewalID(of: subscription.id, on: day)
            }
        for charge in charges { try await storage.save(charge) }
        // Last, because this is what removes the Finding. If saving stops before, it can be confirmed again.
        try await storage.save(subscription)
        return subscription
    }

    /// Starts tracking a Finding as a Usage-based Service, whatever kind it was read as, with a confirmed Charge for
    /// each of its Receipts.
    /// - Parameter amount: what the newest Receipt is for, if the owner corrected it or filled it in.
    @discardableResult
    public func confirm(
        _ id: Finding.ID, as details: UsageBasedServiceDetails, amount: Money? = nil
    ) async throws -> UsageBasedService {
        let finding = try await finding(id)
        let service = try await track(finding, as: details, correcting: finding.latest, to: amount)
        await record(UndoableChange(.confirmedFinding, [service.id])) {
            try await $0.deleteUsageBasedService(service.id)
        }
        return service
    }

    /// Doesn't make it undoable, which is up to the caller.
    func track(
        _ finding: Finding, as details: UsageBasedServiceDetails, correcting corrected: Receipt, to amount: Money?
    ) async throws -> UsageBasedService {
        if let amount, !(amount.amount > 0) { throw ChargeError.invalid([.amount]) }
        let service = UsageBasedService(
            id: finding.itemID(as: .usageBased), details: try details.checked(), source: finding.source)
        let charges = charges(of: finding, for: service.id, correcting: corrected, to: amount) { email, line, _ in
            Charge.usageID(of: service.id, in: email, line: line)
        }
        for charge in charges { try await storage.save(charge) }
        try await storage.save(service)
        return service
    }

    func finding(_ id: Finding.ID) async throws -> Finding {
        guard let finding = try await findings().first(where: { $0.id == id }) else {
            throw FindingError.notFound
        }
        return finding
    }

    /// The Charges its Receipts confirm, oldest first, so that of two with one id the newest stays. A Trial has
    /// none: its price is what it will cost later.
    /// - Parameters:
    ///   - corrected: the Receipt that `price` is for, if there is one. The others keep what was read.
    ///   - id: from the email, the position among its Receipts in this Finding, and the day.
    private func charges(
        of finding: Finding, for itemID: UUID, correcting corrected: Receipt, to price: Money?,
        id: (GmailMessageID, Int, CalendarDay) -> Charge.ID
    ) -> [Charge] {
        var receipts = finding.receipts
        if let price, let index = receipts.firstIndex(of: corrected) { receipts[index].item.price = price }
        var lines: [GmailMessageID: Int] = [:]
        return receipts.compactMap { receipt -> Charge? in
            let line = lines[receipt.emailID, default: 0]
            lines[receipt.emailID] = line + 1
            let day = CalendarDay(receipt.date, in: timeZone())
            guard let price = receipt.item.price, price.amount > 0, !receipt.item.isTrial, day <= today else {
                return nil
            }
            return Charge(
                id: id(receipt.emailID, line, day), itemID: itemID, day: day, amount: price, status: .confirmed)
        }.reversed()
    }
}

public enum FindingError: Error, Equatable {
    case notFound
}

extension FindingError: LocalizedError {
    public var errorDescription: String? { "This Finding is no longer waiting for review." }
}
