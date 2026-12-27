import Foundation

/// A Receipt for something ongoing, reduced to its extracted details. No email text.
public struct Receipt: Hashable, Sendable, Codable {
    /// The address of the Mailbox it was found in.
    public var mailbox: String
    public var emailID: GmailMessageID
    public var date: Date
    public var item: ReceiptItem
    /// Set if the owner filled it in because it couldn't be read. Nil in all others.
    var filledIn: Bool?
    /// When the email arrived. Nil in one read before this was kept.
    var received: Date?

    /// Opens the original email in Gmail.
    public var link: URL { emailID.link(in: mailbox) }

    /// Whether the email only says that something will be charged. It came at least a whole day before noon UTC of the
    /// day it names, so that day hadn't begun yet, not even far east of UTC.
    var isAnnouncement: Bool {
        guard let received else { return false }
        return CalendarDay(date, in: .gmt).date.timeIntervalSince(received) >= 86_400
    }

    /// When it says what it says: a Charge on its day, and an announcement as soon as it arrives.
    var occurred: Date { isAnnouncement ? received ?? date : date }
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
    public var link: URL { emailID.link(in: mailbox) }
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

extension GmailMessageID {
    /// Opens the original email in Gmail.
    public func link(in mailbox: String) -> URL {
        var link = URLComponents(string: "https://mail.google.com/mail/")!
        link.queryItems = [URLQueryItem(name: "authuser", value: mailbox)]
        link.fragment = "all/\(hex)"
        return link.url!
    }
}

extension ReceiptItem {
    /// Whether both are from one service, even if the name is written differently, such as "Streamly, Inc."
    public func isSameService(as other: ReceiptItem) -> Bool { serviceKey(service) == serviceKey(other.service) }
}

extension Receipt {
    /// Receipts with the same id belong to one Finding.
    var findingID: String { "\(serviceKey(item.service))|\(item.kind.rawValue)|\(mailbox)" }
}

/// The name without the details that vary between Receipts: case, accents, punctuation, a web ending and the
/// legal form of the company.
func serviceKey(_ name: String) -> String {
    var words = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        .split { !$0.isLetter && !$0.isNumber && $0 != "+" }.map(String.init)
    let endings: Set = ["inc", "llc", "ltd", "limited", "gmbh", "bv", "pbc", "corp", "com"]
    while words.count > 1, let last = words.last, endings.contains(last) { words.removeLast() }
    return words.joined(separator: " ")
}
