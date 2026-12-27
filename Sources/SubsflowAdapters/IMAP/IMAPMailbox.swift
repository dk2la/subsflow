import Foundation
import SubsflowCore

/// A Gmail Mailbox reached over IMAP with an app password.
///
/// Read-only: All Mail is opened with `EXAMINE`, and emails are fetched with `BODY.PEEK`, which doesn't mark
/// them as read. It connects when first used and reconnects after an error. Make one for each Scan and call
/// `close()` when it is done.
public actor IMAPMailbox: Mailbox {
    private static let batchSize = 200

    public nonisolated let address: String
    private let password: AppPassword
    private let transport: @Sendable () -> any IMAPTransport
    private var connection: IMAPConnection?
    private var uids: [GmailMessageID: UInt32] = [:]

    public init(address: String, password: AppPassword) {
        self.init(address: address, password: password, transport: { TLSTransport() })
    }

    init(address: String, password: AppPassword, transport: @escaping @Sendable () -> any IMAPTransport) {
        self.address = address
        self.password = password
        self.transport = transport
    }

    public func headers(in range: DateInterval) async throws -> [EmailHeader] {
        try await connected { connection in
            // IMAP searches by whole days in the server's time zone, so ask for a day more on both sides.
            let day: TimeInterval = 86_400
            let since = Self.searchDate(range.start.addingTimeInterval(-day))
            let before = Self.searchDate(range.end.addingTimeInterval(2 * day))
            let found = try await connection.search("SINCE \(since) BEFORE \(before)")

            var headers: [EmailHeader] = []
            for start in stride(from: 0, to: found.count, by: Self.batchSize) {
                try Task.checkCancellation()
                let emails = try await connection.fetch(
                    found[start..<min(start + Self.batchSize, found.count)],
                    "X-GM-MSGID INTERNALDATE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)]")
                for email in emails {
                    // Gmail can also report flag changes here, which have no message id.
                    guard let id = email["X-GM-MSGID"]?.text.flatMap(GmailMessageID.init(decimal:)),
                        let uid = email["UID"]?.text.flatMap({ UInt32($0) }),
                        let date = email["INTERNALDATE"]?.text.flatMap(Self.internalDate)
                    else { continue }
                    let message = MIMEMessage(email["BODY"]?.data ?? Data())
                    uids[id] = uid
                    headers.append(
                        EmailHeader(
                            id: id, sender: message.header("from") ?? "", subject: message.header("subject") ?? "",
                            date: date))
                }
            }
            return headers
        }
    }

    public func text(of id: GmailMessageID) async throws -> String? {
        try await connected { connection in
            var uid = uids[id]
            if uid == nil { uid = try await connection.search("X-GM-MSGID \(id.value)").first }
            guard let uid else { return nil }
            let emails = try await connection.fetch([uid], "BODY.PEEK[]<0.\(MIMEMessage.maximumBytes)>")
            return emails.lazy.compactMap { $0["BODY"]?.data }.first.map { MIMEMessage($0).readableText }
        }
    }

    public func checkAccess() async throws { try await connected { _ in } }

    public func close() async { disconnect() }

    private func disconnect() {
        connection?.close()
        connection = nil
        uids = [:]
    }

    /// Runs a step on the open connection, opening one if needed. After an error the connection's state is
    /// unknown, so it is dropped.
    private func connected<Value>(_ step: (IMAPConnection) async throws -> Value) async throws -> Value {
        do {
            if let connection { return try await step(connection) }
            let opened = try await IMAPConnection.open(transport(), address: address, password: password)
            connection = opened
            return try await step(opened)
        } catch {
            disconnect()
            throw error
        }
    }

    // MARK: Dates

    private static let months = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ]

    /// Such as `1-Dec-2026`.
    private static func searchDate(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = calendar.dateComponents([.day, .month, .year], from: date)
        return "\(parts.day!)-\(months[parts.month! - 1])-\(parts.year!)"
    }

    /// From ` 1-Dec-2026 09:30:00 +0700`.
    private static func internalDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "d-MMM-yyyy HH:mm:ss Z"
        return formatter.date(from: text.trimmingCharacters(in: .whitespaces))
    }
}

/// A Google app password. It can't be printed by accident.
public struct AppPassword: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let value: String

    /// Google shows app passwords in groups of four. The spaces are not part of them.
    public init(_ text: String) { value = text.filter { !$0.isWhitespace } }

    public var description: String { "<app password>" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
