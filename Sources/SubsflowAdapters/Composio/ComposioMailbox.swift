import Foundation
import SubsflowCore

/// A Gmail Mailbox reached through Composio, after signing in with Google. `ComposioSignIn` makes the first one.
///
/// Read-only: `ComposioClient` can send Gmail nothing but `GET`.
public actor ComposioMailbox: Mailbox {
    /// Gmail allows about 300 emails a minute, so more at once would only mean more waiting.
    private static let requestsAtOnce = 4

    public nonisolated let address: String
    /// Composio's id for the connection. Not a secret: it is useless without the API key.
    public nonisolated let accountID: String
    private let client: ComposioClient
    private var isChecked = false

    /// A Mailbox that was connected before.
    public init(address: String, accountID: String, key: ComposioKey) {
        self.init(address: address, accountID: accountID, client: ComposioClient(key: key))
    }

    init(address: String, accountID: String, client: ComposioClient) {
        self.address = address
        self.accountID = accountID
        self.client = client
    }

    public func headers(in range: DateInterval) async throws -> [EmailHeader] {
        try await checkAddress()
        // A minute more on both sides, so that rounding never leaves an email out.
        let search =
            "after:\(Int(range.start.timeIntervalSince1970) - 60) before:\(Int(range.end.timeIntervalSince1970) + 60)"
        let ids = try await list(search)

        let client = client
        let account = accountID
        return try await withThrowingTaskGroup(of: EmailHeader?.self) { group in
            var headers: [EmailHeader] = []
            var waiting = ids[...]
            for id in waiting.prefix(Self.requestsAtOnce) {
                group.addTask { try await Self.header(of: id, client, account) }
            }
            waiting = waiting.dropFirst(Self.requestsAtOnce)
            while let header = try await group.next() {
                if let header { headers.append(header) }
                if let id = waiting.popFirst() {
                    group.addTask { try await Self.header(of: id, client, account) }
                }
            }
            return headers
        }
    }

    public func text(of id: GmailMessageID) async throws -> String? {
        struct Message: Decodable { var raw: String }
        try await checkAddress()
        let reply = try await client.gmail(
            "messages/\(id.hex)", ["format": "raw", "fields": "raw"], account: accountID, as: Message.self)
        guard let message = try Self.content(of: reply) else { return nil }

        // Four characters hold three bytes.
        let start = message.raw.utf8.prefix((MIMEMessage.maximumBytes / 3 + 1) * 4).map { character in
            switch character {
            case UInt8(ascii: "-"): UInt8(ascii: "+")
            case UInt8(ascii: "_"): UInt8(ascii: "/")
            default: character
            }
        }
        let padding = Data(repeating: UInt8(ascii: "="), count: (4 - start.count % 4) % 4)
        guard let source = Data(base64Encoded: Data(start) + padding) else { throw Self.unreadable }
        return MIMEMessage(source.prefix(MIMEMessage.maximumBytes)).readableText
    }

    private static let unreadable = MailboxError.unexpectedResponse("Gmail sent an email in a form Subsflow can't read.")

    /// Makes sure, once, that the Google account behind the connection is this Mailbox. Otherwise its emails
    /// would be recorded under the wrong address.
    private func checkAddress() async throws {
        guard !isChecked else { return }
        switch try await owner() {
        case .matches: isChecked = true
        case .differs(let other): throw Self.wrongAddress(other, expected: address)
        case .refused: throw Self.refused
        }
    }

    enum Owner: Equatable {
        case matches
        case differs(String)
        case refused
    }

    /// Whose Mailbox Google says the connection reads.
    func owner() async throws -> Owner {
        struct Profile: Decodable { var emailAddress: String }
        guard case .found(let profile) = try await client.gmail("profile", account: accountID, as: Profile.self) else {
            return .refused
        }
        return Self.normalized(profile.emailAddress) == Self.normalized(address)
            ? .matches : .differs(profile.emailAddress)
    }

    /// Google ignores dots in the name of a Gmail address, and `googlemail.com` is another name for `gmail.com`.
    private static func normalized(_ address: String) -> String {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let at = address.lastIndex(of: "@") else { return address }
        guard ["gmail.com", "googlemail.com"].contains(address[address.index(after: at)...]) else { return address }
        return address[..<at].replacing(".", with: "") + "@gmail.com"
    }

    static func wrongAddress(_ other: String, expected: String) -> MailboxError {
        .signInRefused(
            "You signed in to Google as \(other), but this Mailbox is \(expected). Sign in again and choose \(expected).")
    }

    static let refused = MailboxError.signInRefused(
        """
        Google doesn't let Composio read this Mailbox. The connection has ended or permission wasn't given. \
        Sign in with Google again, or use an app password.
        """)

    private static func content<Value>(of reply: ComposioClient.GmailReply<Value>) throws -> Value? {
        switch reply {
        case .found(let value): value
        case .missing: nil
        case .refused: throw refused
        }
    }

    /// The ids of every matching email, which is all that Gmail lists.
    private func list(_ search: String) async throws -> [String] {
        struct Page: Decodable {
            struct Message: Decodable { var id: String }
            var messages: [Message]?
            var nextPageToken: String?
        }
        var ids: [String] = []
        var query = ["q": search, "maxResults": "500", "fields": "messages/id,nextPageToken"]
        while true {
            let reply = try await client.gmail("messages", query, account: accountID, as: Page.self)
            guard let page = try Self.content(of: reply) else {
                throw MailboxError.unexpectedResponse("Gmail couldn't list the emails.")
            }
            ids += (page.messages ?? []).map(\.id)
            guard let next = page.nextPageToken, !next.isEmpty else { return ids }
            query["pageToken"] = next
        }
    }

    private static func header(of id: String, _ client: ComposioClient, _ account: String) async throws -> EmailHeader?
    {
        struct Message: Decodable {
            struct Payload: Decodable { var headers: [Header]? }
            struct Header: Decodable {
                var name: String
                var value: String
            }
            var id: String
            var internalDate: String
            var payload: Payload?
        }
        // `fields` keeps the snippet, which is email text, out of the answer.
        let reply = try await client.gmail(
            "messages/\(id)", ["format": "metadata", "fields": "id,internalDate,payload/headers"], account: account,
            as: Message.self)
        guard let message = try content(of: reply) else { return nil }
        guard let id = GmailMessageID(hex: message.id), let milliseconds = Double(message.internalDate) else {
            throw unreadable
        }
        func value(_ name: String) -> String {
            guard let header = message.payload?.headers?.first(where: { $0.name.lowercased() == name }) else { return "" }
            // Read like the source of an email, because some values still have encoded words.
            let line = header.value.components(separatedBy: .newlines).joined(separator: " ")
            return MIMEMessage(Data("\(name): \(line)".utf8)).header(name) ?? ""
        }
        return EmailHeader(
            id: id, sender: value("from"), subject: value("subject"),
            date: Date(timeIntervalSince1970: milliseconds / 1000))
    }
}
