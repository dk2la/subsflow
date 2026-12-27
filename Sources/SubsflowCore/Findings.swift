import Foundation

/// A Receipt for something ongoing, reduced to its extracted details. No email text.
public struct Receipt: Hashable, Sendable, Codable {
    /// The address of the Mailbox it was found in.
    public var mailbox: String
    public var emailID: GmailMessageID
    public var date: Date
    public var item: ReceiptItem

    /// Opens the original email in Gmail.
    public var link: URL { gmailLink(mailbox: mailbox, emailID: emailID) }
}

/// An email that looks like a Receipt but that the reader couldn't read, for the owner to review. The sender
/// and subject are kept because nothing else says what it is.
public struct UnreadableReceipt: Hashable, Sendable, Codable {
    public var mailbox: String
    public var emailID: GmailMessageID
    public var date: Date
    public var sender: String
    public var subject: String
    public var reason: String

    /// Opens the original email in Gmail.
    public var link: URL { gmailLink(mailbox: mailbox, emailID: emailID) }
}

/// A Subscription or Usage-based Service that Receipts in one Mailbox point to.
public struct Finding: Hashable, Sendable, Identifiable {
    /// Stays the same from one Scan to the next.
    public var id: String
    /// The supporting Receipts, newest first. Never empty.
    public var receipts: [Receipt]

    public var latest: Receipt { receipts[0] }
    public var mailbox: String { latest.mailbox }
    public var service: String { latest.item.service }
    public var kind: ReceiptItem.Kind { latest.item.kind }
}

private func gmailLink(mailbox: String, emailID: GmailMessageID) -> URL {
    var link = URLComponents(string: "https://mail.google.com/mail/")!
    link.queryItems = [URLQueryItem(name: "authuser", value: mailbox)]
    link.fragment = "all/\(emailID.hex)"
    return link.url!
}
