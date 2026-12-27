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
    private var connected: [ConnectedMailbox.ID: ConnectedMailbox] = [:]
    private var services: [UsageBasedService.ID: UsageBasedService] = [:]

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
        guard var subscription = tracked[id] else { return false }
        let charges = try change(&subscription)
        tracked[id] = subscription
        for charge in charges where taken[charge.id] == nil { taken[charge.id] = charge }
        return true
    }

    public func charges() -> [Charge] { Array(taken.values) }

    public func save(_ charge: Charge) { taken[charge.id] = charge }

    public func updateCharge(_ id: Charge.ID, _ change: @Sendable (inout Charge) -> Void) -> Bool {
        guard var charge = taken[id] else { return false }
        change(&charge)
        taken[id] = charge
        return true
    }

    public func mailboxes() -> [ConnectedMailbox] { Array(connected.values) }

    public func save(_ mailbox: ConnectedMailbox) { connected[mailbox.id] = mailbox }

    public func updateMailbox(
        _ address: ConnectedMailbox.ID, _ change: @Sendable (inout ConnectedMailbox) -> Void
    ) -> Bool {
        guard var mailbox = connected[address] else { return false }
        change(&mailbox)
        connected[address] = mailbox
        return true
    }

    public func removeMailbox(_ address: ConnectedMailbox.ID) { connected[address] = nil }

    public func usageBasedServices() -> [UsageBasedService] { Array(services.values) }

    public func save(_ service: UsageBasedService) { services[service.id] = service }

    public func updateUsageBasedService(
        _ id: UsageBasedService.ID, _ change: @Sendable (inout UsageBasedService) -> Void
    ) -> Bool {
        guard var service = services[id] else { return false }
        change(&service)
        services[id] = service
        return true
    }
}
