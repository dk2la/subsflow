import Foundation

/// Which email in which Mailbox. Two are equal however the address of the Mailbox is written.
public struct EmailReference: Hashable, Sendable, Codable {
    /// The address of the Mailbox, as it was written when the email was found.
    public let mailbox: String
    public let id: GmailMessageID

    public init(_ mailbox: String, _ id: GmailMessageID) { (self.mailbox, self.id) = (mailbox, id) }

    /// Opens the original email in Gmail.
    public var link: URL { id.link(in: mailbox) }

    public static func == (a: EmailReference, b: EmailReference) -> Bool {
        a.id == b.id && (a.mailbox == b.mailbox || GmailAddress.canonical(a.mailbox) == GmailAddress.canonical(b.mailbox))
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension GmailMessageID {
    fileprivate func link(in mailbox: String) -> URL {
        var link = URLComponents(string: "https://mail.google.com/mail/")!
        link.queryItems = [URLQueryItem(name: "authuser", value: mailbox)]
        link.fragment = "all/\(hex)"
        return link.url!
    }
}

extension Finding {
    /// The same id with the canonical address in it. Earlier versions of the app kept the address as it was written.
    static func canonical(_ id: Finding.ID) -> Finding.ID {
        let parts = id.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3 else { return id }
        return "\(parts[0])|\(parts[1])|\(GmailAddress.canonical(String(parts[2])))"
    }
}
