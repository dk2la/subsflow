import Foundation

/// Everything the core keeps. Each concern has its own protocol.
public protocol Storage: ScannedEmailStorage, SubscriptionStorage, ChargeStorage, UsageBasedServiceStorage,
    MailboxStorage, NoticeStorage, DismissalStorage
{}

/// Where the core keeps what it learned from emails.
public protocol ScannedEmailStorage: Sendable {
    func scannedEmails() async throws -> [ScannedEmail]

    /// Saves one email's result, replacing any earlier one for the same Mailbox and message id.
    func save(_ email: ScannedEmail) async throws
}

/// What remains of an email once it has been read. Holds no email text.
public struct ScannedEmail: Hashable, Sendable, Codable {
    public enum Outcome: Hashable, Sendable, Codable {
        /// Empty if the email showed nothing ongoing, such as a one-time payment. It is still recorded, so
        /// the next Scan doesn't read it again.
        case receipts([Receipt])
        case unreadable(UnreadableReceipt)
    }

    public var mailbox: String
    public var emailID: GmailMessageID
    public var outcome: Outcome

    public init(mailbox: String, emailID: GmailMessageID, outcome: Outcome) {
        self.mailbox = mailbox
        self.emailID = emailID
        self.outcome = outcome
    }
}
