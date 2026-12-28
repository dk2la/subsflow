import Foundation

/// A read-only connection to one Gmail Mailbox.
///
/// App password (IMAP) and Composio are interchangeable implementations. An implementation must never change,
/// delete or mark as read anything in the Mailbox. A Scan calls it for one thing at a time.
///
/// Throw `MailboxError` when the Mailbox as a whole can't be used. That stops the Scan; emails already read
/// stay recorded, so running the Scan again carries on from there.
public protocol Mailbox: Sendable {
    /// The Gmail address. It identifies the Mailbox, so it is the same whichever connection is used.
    var address: String { get }

    /// The headers of every email received in the range, in any order, without downloading email text.
    /// Extra emails outside the range are fine: the core drops them.
    func headers(in range: DateInterval) async throws -> [EmailHeader]

    /// The readable text of one email, with markup removed, or nil if the email no longer exists.
    /// Called only for emails whose header could be that of a Receipt.
    func text(of id: GmailMessageID) async throws -> String?

    /// Throws `MailboxError` if the Mailbox can't be used, such as with a wrong password.
    func checkAccess() async throws

    /// Ends the connection. It isn't used afterwards.
    func close() async
}

extension Mailbox {
    /// Asks for the headers of no time at all, which still needs access.
    public func checkAccess() async throws {
        _ = try await headers(in: DateInterval(start: Date(), duration: 0))
    }

    /// Does nothing, for connections that hold nothing open.
    public func close() async {}
}

public enum MailboxError: Error, Equatable {
    /// Google refused the password or sign-in. The text says what the owner can do about it.
    case signInRefused(String)
    /// The Mailbox couldn't be reached, or the connection was lost.
    case unreachable(String)
    /// The Mailbox answered in a way we can't use.
    case unexpectedResponse(String)
}

extension MailboxError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .signInRefused(let text), .unreachable(let text), .unexpectedResponse(let text): text
        }
    }
}

/// Gmail's own id for an email. It is the same through IMAP (`X-GM-MSGID`, decimal) and the Gmail API
/// (`id`, hexadecimal), which is what keeps a change of connection from creating duplicates.
public struct GmailMessageID: Hashable, Sendable, Codable {
    public let value: UInt64

    public init(_ value: UInt64) { self.value = value }

    /// From IMAP's decimal `X-GM-MSGID`.
    public init?(decimal: String) {
        guard let value = UInt64(decimal) else { return nil }
        self.value = value
    }

    /// From the Gmail API's hexadecimal message `id`.
    public init?(hex: String) {
        guard let value = UInt64(hex, radix: 16) else { return nil }
        self.value = value
    }

    public var hex: String { String(value, radix: 16) }
}

/// What is known about an email before its text is downloaded.
public struct EmailHeader: Hashable, Sendable {
    public var id: GmailMessageID
    /// Name and address, such as `Streamly <billing@streamly.example>`.
    public var sender: String
    public var subject: String
    /// When Gmail received it.
    public var date: Date

    public init(id: GmailMessageID, sender: String, subject: String, date: Date) {
        self.id = id
        self.sender = sender
        self.subject = subject
        self.date = date
    }
}

/// An email with its text. It exists only while a Receipt is being read and is never stored.
public struct Email: Sendable {
    public var header: EmailHeader
    public var text: String

    public init(header: EmailHeader, text: String) {
        self.header = header
        self.text = text
    }
}
