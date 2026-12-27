import Foundation

/// Where the core keeps what it learned from emails.
public protocol Storage: Sendable {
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
}

/// Storage that lasts as long as the process, for the Mac tool, tests and previews.
public actor InMemoryStorage: Storage {
    private struct Key: Hashable {
        var mailbox: String
        var emailID: GmailMessageID
    }

    private var emails: [Key: ScannedEmail] = [:]

    public init() {}

    public func scannedEmails() -> [ScannedEmail] { Array(emails.values) }

    public func save(_ email: ScannedEmail) {
        emails[Key(mailbox: email.mailbox, emailID: email.emailID)] = email
    }
}
