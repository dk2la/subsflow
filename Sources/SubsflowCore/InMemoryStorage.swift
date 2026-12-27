import Foundation

/// Storage that lasts as long as the process, for the Mac tool, tests and previews.
public actor InMemoryStorage: Storage {
    private struct Key: Hashable {
        var mailbox: String
        var emailID: GmailMessageID
    }

    private var emails: [Key: ScannedEmail] = [:]
    private var tracked: [Subscription.ID: Subscription] = [:]

    public init() {}

    public func scannedEmails() -> [ScannedEmail] { Array(emails.values) }

    public func save(_ email: ScannedEmail) {
        emails[Key(mailbox: email.mailbox, emailID: email.emailID)] = email
    }
    public func subscriptions() -> [Subscription] { Array(tracked.values) }

    public func save(_ subscription: Subscription) { tracked[subscription.id] = subscription }

    public func updateSubscription(_ id: Subscription.ID, _ change: @Sendable (inout Subscription) -> Void) -> Bool {
        guard var subscription = tracked[id] else { return false }
        change(&subscription)
        tracked[id] = subscription
        return true
    }
}
