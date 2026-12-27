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
    private var connections: [ConnectedMailbox.ID: MailboxConnection] = [:]
    private var lastScans: [ConnectedMailbox.ID: Date] = [:]
    private var services: [UsageBasedService.ID: UsageBasedService] = [:]
    private var seen: Set<Notice.ID> = []
    private var dismissed: Set<DismissedReceipt> = []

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
        try updateSubscription(id, deletingExpected: [], change)
    }

    public func updateSubscription(
        _ id: Subscription.ID, deletingExpected unwanted: Set<Charge.ID>,
        _ change: @Sendable (inout Subscription) throws -> [Charge]
    ) rethrows -> Bool {
        guard var subscription = tracked[id] else { return false }
        let charges = try change(&subscription)
        for id in unwanted where taken[id]?.status == .expected { taken[id] = nil }
        tracked[id] = subscription
        for charge in charges where taken[charge.id] == nil { taken[charge.id] = charge }
        return true
    }

    public func deleteSubscription(_ id: Subscription.ID) -> Bool { tracked.removeValue(forKey: id) != nil }

    public func charges() -> [Charge] { Array(taken.values) }

    public func save(_ charge: Charge) { taken[charge.id] = charge }

    public func updateCharge(_ id: Charge.ID, _ change: @Sendable (inout Charge) -> Void) -> Bool {
        guard var charge = taken[id] else { return false }
        change(&charge)
        taken[id] = charge
        return true
    }

    public func deleteCharges(_ ids: Set<Charge.ID>) { for id in ids { taken[id] = nil } }

    public func mailboxes() -> [ConnectedMailbox] {
        connections.map { ConnectedMailbox(address: $0, connection: $1, lastScan: lastScans[$0]) }
    }

    public func connectMailbox(_ address: ConnectedMailbox.ID, through connection: MailboxConnection) {
        connections[address] = connection
    }

    public func disconnectMailbox(_ address: ConnectedMailbox.ID) { connections[address] = nil }

    public func saveLastScan(of address: ConnectedMailbox.ID, _ time: Date) { lastScans[address] = time }

    public func seenNotices() -> Set<Notice.ID> { seen }

    public func setSeen(_ isSeen: Bool, _ id: Notice.ID) {
        if isSeen { seen.insert(id) } else { seen.remove(id) }
    }

    public func dismissedReceipts() -> [DismissedReceipt] { Array(dismissed) }

    public func dismiss(_ receipts: [DismissedReceipt]) { dismissed.formUnion(receipts) }

    public func restore(_ receipts: [DismissedReceipt]) { dismissed.subtract(receipts) }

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

    public func deleteUsageBasedService(_ id: UsageBasedService.ID) -> Bool { services.removeValue(forKey: id) != nil }
}
