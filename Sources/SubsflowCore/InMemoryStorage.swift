import Foundation

/// Storage that lasts as long as the process, for the Mac tool, tests and previews.
public actor InMemoryStorage: Storage {
    private struct Key: Hashable {
        var mailbox: String
        var emailID: GmailMessageID
    }

    private var emails: [Key: ScannedEmail] = [:]
    private var tracked: [Subscription.ID: Subscription] = [:]
    private var taken: [Charge.ID: Charge] = [:]

    public init() {}

    public func scannedEmails() -> [ScannedEmail] { Array(emails.values) }

    public func save(_ email: ScannedEmail) {
        emails[Key(mailbox: email.mailbox, emailID: email.emailID)] = email
    }

    public func subscriptions() -> [Subscription] { Array(tracked.values) }

    public func save(_ subscription: Subscription) { tracked[subscription.id] = subscription }

    public func updateSubscription(_ id: Subscription.ID, _ change: @Sendable (inout Subscription) throws -> [Charge])
        rethrows -> Bool
    {
        try updateSubscription(id, deleting: [], change)
    }

    public func updateSubscription(
        _ id: Subscription.ID, deleting unwanted: Set<Charge.ID>,
        _ change: @Sendable (inout Subscription) throws -> [Charge]
    ) rethrows -> Bool {
        guard var subscription = tracked[id] else { return false }
        let charges = try change(&subscription)
        for id in unwanted where taken[id]?.status == .expected { taken[id] = nil }
        tracked[id] = subscription
        for charge in charges where taken[charge.id] == nil { taken[charge.id] = charge }
        return true
    }

    public func deleteSubscription(_ id: Subscription.ID) -> Bool {
        taken = taken.filter { $1.itemID != id }
        return tracked.removeValue(forKey: id) != nil
    }

    public func charges() -> [Charge] { Array(taken.values) }

    public func save(_ charge: Charge) { taken[charge.id] = charge }

    public func updateCharge(_ id: Charge.ID, _ change: @Sendable (inout Charge) -> Void) -> Bool {
        guard var charge = taken[id] else { return false }
        change(&charge)
        taken[id] = charge
        return true
    }
}
