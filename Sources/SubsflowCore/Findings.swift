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
    /// The day that was for the owner. Kept, so that it stays the same on every device and wherever the owner goes.
    var receivedDay: CalendarDay?

    public var email: EmailReference { EmailReference(mailbox, emailID) }

    /// Opens the original email in Gmail.
    public var link: URL { email.link }

    /// Whether the email only says that something will be charged: the day it names hadn't begun yet for the owner when it
    /// came. Early in the morning far east of UTC it had, although it was still the day before in UTC.
    var isAnnouncement: Bool {
        guard let day = receivedDay ?? received.map({ CalendarDay($0, in: .gmt) }) else { return false }
        return day < CalendarDay(date, in: .gmt)
    }

    /// The day it is for. One that the email names is the same wherever the owner is.
    func day(in timeZone: TimeZone) -> CalendarDay { CalendarDay(date, in: item.date == nil ? timeZone : .gmt) }

    /// The same Receipt for a Charge on another day, which the owner says it is for. So it doesn't only announce one.
    func charged(on day: CalendarDay) -> Receipt {
        var receipt = self
        (receipt.date, receipt.item.date) = (day.date, day.date)
        receipt.received = received.map { max($0, day.date) }
        receipt.receivedDay = receivedDay.map { max($0, day) }
        return receipt
    }

    /// When it says what it says: a Charge on its day, and an announcement as soon as it arrives.
    var occurred: Date { isAnnouncement ? received ?? date : date }
}

/// An email that looks like a Receipt but that the reader couldn't read, for the owner to review. The sender
/// and subject are kept because nothing else says what it is, and only until it has been read, filled in or dismissed.
public struct UnreadableReceipt: Hashable, Sendable, Codable {
    public var mailbox: String
    public var emailID: GmailMessageID
    public var date: Date
    public var sender: String
    public var subject: String
    public var reason: String

    /// Without what only helps the owner to recognise it.
    public var withoutSender: UnreadableReceipt {
        var receipt = self
        (receipt.sender, receipt.subject) = ("", "")
        return receipt
    }

    public var email: EmailReference { EmailReference(mailbox, emailID) }

    /// Opens the original email in Gmail.
    public var link: URL { email.link }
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

extension ReceiptItem {
    /// Whether both are from one service, even if the name is written differently, such as "Streamly, Inc."
    public func isSameService(as other: ReceiptItem) -> Bool { serviceKey(service) == serviceKey(other.service) }
}

extension Receipt {
    /// Receipts with the same id belong to one Finding.
    var findingID: String { "\(serviceKey(item.service))|\(item.kind.rawValue)|\(GmailAddress.canonical(mailbox))" }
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
