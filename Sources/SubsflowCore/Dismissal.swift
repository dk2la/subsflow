import Foundation

/// One Receipt that the owner dismissed from the review list.
public struct DismissedReceipt: Hashable, Sendable {
    /// The address of the Mailbox the email is in.
    public let mailbox: String
    public let emailID: GmailMessageID
    /// The Finding the Receipt belonged to. Nil for everything the email shows, however it is read later.
    public let findingID: Finding.ID?

    public init(mailbox: String, emailID: GmailMessageID, findingID: Finding.ID?) {
        self.mailbox = mailbox
        self.emailID = emailID
        self.findingID = findingID
    }
}

/// What one dismissal hid, for `undo`.
public struct Dismissal: Hashable, Sendable {
    let receipts: [DismissedReceipt]
}

/// Where the core keeps which Receipts the owner dismissed.
public protocol DismissalStorage: Sendable {
    func dismissedReceipts() async throws -> [DismissedReceipt]

    /// Adds all of them, or none if it fails.
    func dismiss(_ receipts: [DismissedReceipt]) async throws

    /// Takes all of them out again, or none if it fails.
    func restore(_ receipts: [DismissedReceipt]) async throws
}
