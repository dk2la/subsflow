import Foundation

/// One Receipt that the owner dismissed from the review list.
public struct DismissedReceipt: Hashable, Sendable {
    public let email: EmailReference
    /// The Finding the Receipt belonged to. Nil for everything the email shows, however it is read later.
    public let findingID: Finding.ID?

    public init(_ email: EmailReference, findingID: Finding.ID?) {
        self.email = email
        self.findingID = findingID.map(Finding.canonical)
    }

    public init(mailbox: String, emailID: GmailMessageID, findingID: Finding.ID?) {
        self.init(EmailReference(mailbox, emailID), findingID: findingID)
    }
}

/// Where the core keeps which Receipts the owner dismissed.
public protocol DismissalStorage: Sendable {
    func dismissedReceipts() async throws -> [DismissedReceipt]

    /// Adds all of them, or none if it fails.
    func dismiss(_ receipts: [DismissedReceipt]) async throws

    /// Takes all of them out again, or none if it fails.
    func restore(_ receipts: [DismissedReceipt]) async throws
}
