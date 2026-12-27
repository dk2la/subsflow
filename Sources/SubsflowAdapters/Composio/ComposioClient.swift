import Foundation
import SubsflowCore

/// A Composio project API key. It can't be printed by accident.
public struct ComposioKey: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let value: String

    public init(_ text: String) { value = text.trimmingCharacters(in: .whitespacesAndNewlines) }

    public var description: String { "<Composio key>" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// Composio's REST API v3.1, and Gmail's API through it.
///
/// https://docs.composio.dev/reference
struct ComposioClient: Sendable {
    typealias Send = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    /// What Gmail said to a request that Composio passed on.
    enum GmailReply<Value: Sendable>: Sendable {
        case found(Value)
        case missing
        /// Google doesn't let Composio read the Mailbox, or no longer does.
        case refused
    }

    private static let base = URL(string: "https://backend.composio.dev/api/v3.1/")!

    /// Gmail's limit is counted per minute, so together these outlast it.
    private static let pauses: [Duration] = [2, 4, 8, 16, 32, 32].map { .seconds($0) }
    private static let longestPause = Duration.seconds(120)

    /// Nothing is cached or kept, because answers contain email.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()

    private let key: ComposioKey
    private let send: Send
    let pause: @Sendable (Duration) async throws -> Void

    init(key: ComposioKey) {
        self.init(
            key: key,
            send: { request in
                let (data, response) = try await Self.session.data(for: request, delegate: NoRedirects())
                guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                return (data, response)
            },
            pause: { try await Task.sleep(for: $0) })
    }

    init(key: ComposioKey, send: @escaping Send, pause: @escaping @Sendable (Duration) async throws -> Void) {
        self.key = key
        self.send = send
        self.pause = pause
    }

    // MARK: Gmail

    /// Reads one thing from Gmail. There is no way to send Gmail anything but `GET`, so the Mailbox stays as
    /// it is even though Composio's access would allow changes.
    ///
    /// This uses Composio's proxy rather than its Gmail tools. The form of a tool's result isn't documented,
    /// and `GMAIL_FETCH_EMAILS` leaves out emails it couldn't load without saying so. The proxy returns
    /// Google's own answer.
    func gmail<Value: Decodable & Sendable>(
        _ path: String, _ query: [String: String] = [:], account: String, as type: Value.Type = Value.self
    ) async throws -> GmailReply<Value> {
        let body = Proxy.Body(
            connected_account_id: account, endpoint: "https://gmail.googleapis.com/gmail/v1/users/me/\(path)",
            parameters: query.sorted { $0.key < $1.key }.map { .init(name: $0.key, value: $0.value) })
        let encoded = try JSONEncoder().encode(body)
        return try await retrying {
            let data: Data
            switch try await answer("POST", "tools/execute/proxy", body: encoded) {
            case .ok(let answer): data = answer
            case .limited(let pause): return .again(after: pause)
            case .rejected(let status):
                // Composio has no documented code for an ended connection, so ask it.
                guard try await self.status(of: account) == .active else { return .done(.refused) }
                throw Self.unexpected(status)
            }
            switch try decode(Proxy.Status.self, data).status {
            case 200: return .done(.found(try decode(Proxy.Content<Value>.self, data).data))
            case 401: return .done(.refused)
            case 403:
                // https://developers.google.com/workspace/gmail/api/guides/handle-errors
                let failure = try? decode(Proxy.Content<Proxy.GmailFailure>.self, data).data.error
                let reasons = failure?.errors?.compactMap(\.reason) ?? []
                if reasons.contains("dailyLimitExceeded") {
                    throw MailboxError.unreachable("Composio has used up its Gmail limit for today. Try again tomorrow.")
                }
                return reasons.contains { $0.lowercased().hasSuffix("ratelimitexceeded") }
                    ? .again(after: nil) : .done(.refused)
            case 404: return .done(.missing)
            case 429, 500...599: return .again(after: nil)
            case let status: throw MailboxError.unexpectedResponse("Gmail refused a request (\(status)).")
            }
        }
    }

    // MARK: Connected accounts

    enum AccountStatus: Sendable {
        case active
        /// The owner may still be signing in.
        case waiting
        case ended
    }

    /// Marks the connections made by Subsflow in the owner's Composio project.
    private static let userID = "subsflow"
    private static let authConfigName = "Subsflow Gmail"

    /// The Gmail accounts Subsflow has connected, newest first.
    func activeAccounts() async throws -> [String] {
        struct Accounts: Decodable {
            struct Account: Decodable { var id: String }
            var items: [Account]
        }
        let query = ["toolkit_slugs": "gmail", "user_ids": Self.userID, "statuses": "ACTIVE", "limit": "100"]
        return try await get("connected_accounts", query, as: Accounts.self).items.map(\.id)
    }

    /// The settings Subsflow signs in with, made the first time. They use Composio's own Google app, so the
    /// owner needs no Google project.
    ///
    /// They ask for Composio's default access. Composio doesn't say that its app is approved for less, and
    /// Google blocks the sign-in if it isn't.
    func authConfig() async throws -> String {
        struct Configs: Decodable {
            struct Config: Decodable {
                var id: String
                var name: String
                var status: String
            }
            var items: [Config]
        }
        struct Created: Decodable {
            struct Config: Decodable { var id: String }
            var auth_config: Config
        }
        struct Body: Encodable {
            struct Toolkit: Encodable { let slug = "gmail" }
            struct Config: Encodable {
                let type = "use_composio_managed_auth"
                let name = ComposioClient.authConfigName
            }
            let toolkit = Toolkit()
            let auth_config = Config()
        }
        let query = ["toolkit_slug": "gmail", "is_composio_managed": "true", "limit": "200"]
        let existing = try await get("auth_configs", query, as: Configs.self).items
        if let config = existing.first(where: { $0.name == Self.authConfigName && $0.status == "ENABLED" }) {
            return config.id
        }
        return try decode(Created.self, try await once("POST", "auth_configs", body: Body())).auth_config.id
    }

    /// A page where the owner signs in with Google, and the account that becomes active once they have.
    func signInLink(authConfig: String) async throws -> (link: URL, account: String) {
        struct Body: Encodable {
            var auth_config_id: String
            let user_id = ComposioClient.userID
        }
        struct Link: Decodable {
            var redirect_url: String
            var connected_account_id: String
        }
        let answer = try await once("POST", "connected_accounts/link", body: Body(auth_config_id: authConfig))
        let link = try decode(Link.self, answer)
        guard let url = URL(string: link.redirect_url), url.scheme?.lowercased() == "https" else {
            throw MailboxError.unexpectedResponse("Composio sent a sign-in link that isn't secure.")
        }
        return (url, link.connected_account_id)
    }

    func delete(account: String) async throws {
        _ = try await once("DELETE", "connected_accounts/\(account)", body: nil as Bool?)
    }

    func status(of account: String) async throws -> AccountStatus {
        struct Account: Decodable { var status: String }
        let answer = try await retrying { () -> Attempt<Data?> in
            switch try await answer("GET", "connected_accounts/\(account)") {
            case .ok(let data): .done(data)
            case .limited(let pause): .again(after: pause)
            case .rejected(404), .rejected(410): .done(nil)
            case .rejected(let status): throw Self.unexpected(status)
            }
        }
        guard let answer else { return .ended }
        return switch try decode(Account.self, answer).status {
        case "ACTIVE": .active
        case "FAILED", "EXPIRED", "REVOKED": .ended
        default: .waiting
        }
    }

    // MARK: Requests

    private enum Attempt<Value: Sendable> {
        case done(Value)
        case again(after: Duration?)
    }

    private enum Answer {
        case ok(Data)
        /// Limited or unavailable for now, with the wait Composio asks for.
        case limited(Duration?)
        case rejected(Int)
    }

    /// Repeats a step while Composio or Gmail is limiting access. Only for steps that are safe to repeat.
    private func retrying<Value>(_ step: () async throws -> Attempt<Value>) async throws -> Value {
        for usual in Self.pauses {
            switch try await step() {
            case .done(let value): return value
            case .again(let asked):
                let length = asked ?? usual
                guard length <= Self.longestPause else { throw Self.limited }
                try await pause(length)
            }
        }
        if case .done(let value) = try await step() { return value }
        throw Self.limited
    }

    private static let limited = MailboxError.unreachable(
        "Composio or Gmail is limiting access or unavailable at the moment. Try again later.")

    private func answer(_ method: String, _ path: String, query: [String: String] = [:], body: Data? = nil)
        async throws -> Answer
    {
        guard !key.value.isEmpty, key.value.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else {
            throw MailboxError.signInRefused("That doesn't look like a Composio API key. Copy it from Composio again.")
        }
        var url = Self.base.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query.sorted { $0.key < $1.key }.map { .init(name: $0, value: $1) }) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(key.value, forHTTPHeaderField: "x-api-key")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response): (Data, HTTPURLResponse)
        do {
            (data, response) = try await send(request)
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut, .networkConnectionLost: return .limited(nil)
            default: throw MailboxError.unreachable("Couldn't reach Composio: \(error.localizedDescription)")
            }
        }
        // Composio's own messages are never repeated: they can quote what was sent.
        switch response.statusCode {
        case 200..<300: return .ok(data)
        case 401:
            throw MailboxError.signInRefused(
                "Composio refused the API key. Copy the project API key from https://dashboard.composio.dev again.")
        case 402:
            throw MailboxError.unreachable("The Composio plan's allowance is used up. See https://dashboard.composio.dev")
        case 403:
            throw MailboxError.signInRefused(
                """
                This Composio API key isn't allowed to do what Subsflow needs. Use one with full access, or allow \
                auth configs, connected accounts and proxy execute.
                """)
        case 429, 500...599:
            return .limited(response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init).map { .seconds($0) })
        case let status: return .rejected(status)
        }
    }

    private func get<Value: Decodable>(_ path: String, _ query: [String: String], as type: Value.Type) async throws
        -> Value
    {
        let data = try await retrying { () -> Attempt<Data> in
            switch try await answer("GET", path, query: query) {
            case .ok(let data): .done(data)
            case .limited(let pause): .again(after: pause)
            case .rejected(let status): throw Self.unexpected(status)
            }
        }
        return try decode(type, data)
    }

    /// Sends a request that isn't repeated, because it changes something in the owner's Composio project.
    private func once(_ method: String, _ path: String, body: (some Encodable)?) async throws -> Data {
        switch try await answer(method, path, body: body.map { try JSONEncoder().encode($0) }) {
        case .ok(let data): return data
        case .limited: throw Self.limited
        case .rejected(let status): throw Self.unexpected(status)
        }
    }

    private static func unexpected(_ status: Int) -> MailboxError {
        .unexpectedResponse("Composio refused a request (\(status)).")
    }

    private func decode<Value: Decodable>(_ type: Value.Type, _ data: Data) throws -> Value {
        // The error itself is dropped: it can quote the email.
        guard let value = try? JSONDecoder().decode(type, from: data) else {
            throw MailboxError.unexpectedResponse("Composio sent an answer in a form Subsflow can't read.")
        }
        return value
    }
}

/// The proxy's documented request and response.
///
/// https://docs.composio.dev/reference/api-reference/tools/postToolsExecuteProxy
private enum Proxy {
    struct Body: Encodable {
        struct Parameter: Encodable {
            var name: String
            var value: String
            var type = "query"
        }
        var connected_account_id: String
        var endpoint: String
        let method = "GET"
        var parameters: [Parameter]
    }
    struct Status: Decodable { var status: Int }
    struct Content<Value: Decodable>: Decodable { var data: Value }
    struct GmailFailure: Decodable {
        struct Details: Decodable {
            struct Reason: Decodable { var reason: String? }
            var errors: [Reason]?
        }
        var error: Details?
    }
}

/// Following a redirect would send the API key to wherever it points.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}
