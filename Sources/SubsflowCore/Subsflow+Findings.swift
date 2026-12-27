import Foundation

/// What the Receipts of a Finding say about a Subscription, to check before confirming. Details they don't give
/// are nil.
public struct FindingDetails: Hashable, Sendable {
    public let name: String
    /// For a Trial, the regular price it converts to.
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
        price = items.lazy.compactMap(\.price).first
        interval = items.lazy.compactMap(\.renewal).first
        state = finding.latest.item.isTrial ? .trial : .active
        day = CalendarDay(finding.latest.date, in: timeZone)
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

    /// Starts tracking the Subscription of a Finding, with a confirmed Charge for each of its Receipts.
    @discardableResult
    public func confirm(
        _ id: Finding.ID, as details: SubscriptionDetails, state: SubscriptionState = .active
    ) async throws -> Subscription {
        let finding = try await finding(id, .subscription)
        let subscription = Subscription(
            id: finding.itemID, details: try details.checked(today: today), state: state, source: finding.source)
        let charges = charges(of: finding) { _, _, day in Charge.renewalID(of: subscription.id, on: day) }
        for charge in charges { try await storage.save(charge) }
        // Last, because this is what removes the Finding. If saving stops before, it can be confirmed again.
        try await storage.save(subscription)
        await record(UndoableChange(.confirmedFinding, [subscription.id])) {
            try await $0.deleteSubscription(subscription.id)
        }
        return subscription
    }

    /// Starts tracking the Usage-based Service of a Finding, with a confirmed Charge for each of its Receipts.
    @discardableResult
    public func confirm(_ id: Finding.ID, as details: UsageBasedServiceDetails) async throws -> UsageBasedService {
        let finding = try await finding(id, .usageBased)
        let service = UsageBasedService(id: finding.itemID, details: try details.checked(), source: finding.source)
        let charges = charges(of: finding) { email, line, _ in Charge.usageID(of: service.id, in: email, line: line) }
        for charge in charges { try await storage.save(charge) }
        try await storage.save(service)
        await record(UndoableChange(.confirmedFinding, [service.id])) {
            try await $0.deleteUsageBasedService(service.id)
        }
        return service
    }

    private func finding(_ id: Finding.ID, _ kind: ReceiptItem.Kind) async throws -> Finding {
        guard let finding = try await findings().first(where: { $0.id == id && $0.kind == kind }) else {
            throw FindingError.notFound
        }
        return finding
    }

    /// The Charges its Receipts confirm, oldest first, so that of two with one id the newest stays. A Trial has
    /// none: its price is what it will cost later.
    /// - Parameter id: from the email, the position among its Receipts in this Finding, and the day.
    private func charges(
        of finding: Finding, id: (GmailMessageID, Int, CalendarDay) -> Charge.ID
    ) -> [Charge] {
        var lines: [GmailMessageID: Int] = [:]
        return finding.receipts.compactMap { receipt -> Charge? in
            let line = lines[receipt.emailID, default: 0]
            lines[receipt.emailID] = line + 1
            let day = CalendarDay(receipt.date, in: timeZone())
            guard let price = receipt.item.price, price.amount > 0, !receipt.item.isTrial, day <= today else {
                return nil
            }
            return Charge(
                id: id(receipt.emailID, line, day), itemID: finding.itemID, day: day, amount: price, status: .confirmed)
        }.reversed()
    }
}

public enum FindingError: Error, Equatable {
    case notFound
}

extension FindingError: LocalizedError {
    public var errorDescription: String? { "This Finding is no longer waiting for review." }
}
