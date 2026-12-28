import Foundation
import SubsflowCore
import Synchronization

@testable import SubsflowAdapters

/// A made-up Composio project connected to a made-up Gmail Mailbox. It answers in the form that Composio's
/// REST API v3.1 and the Gmail API document.
final class FakeComposio: Sendable {
    struct Message {
        var id: String
        /// Milliseconds since 1970.
        var internalDate: String
        var headers: [(name: String, value: String)]
        var source = ""
    }

    struct Request {
        /// Such as `GET connected_accounts/ca_1`, or `Gmail messages/18c` for one passed on to Gmail.
        var name: String
        var query: [String: String] = [:]
        var body: Data?
    }

    /// An answer given once, instead of the usual one, to the next request with this name.
    struct Exception {
        var request: String
        var status: Int = 200
        /// Thrown instead of an answer.
        var error: URLError.Code?
        var headers: [String: String] = [:]
        var body = #"{"error":{"message":"echoes ak_secret","status":0,"request_id":"req_1"}}"#
    }

    struct State {
        var messages: [Message] = []
        /// What Google says each connected account's address is.
        var addresses = ["ca_1": "owner@example.com"]
        var statuses = ["ca_1": "ACTIVE"]
        var authConfigs: [(id: String, name: String)] = []
        /// The account the next sign-in link creates, and the statuses it goes through.
        var nextAccount: (id: String, address: String, statuses: [String])?
        var pageSize = 2
        var exceptions: [Exception] = []
        var requests: [Request] = []
        var pauses: [Duration] = []
        var pending: [String: [String]] = [:]
    }

    struct Unexpected: Error { var request: String }

    let state: Mutex<State>
    init(_ prepare: (inout State) -> Void = { _ in }) {
        var initial = State()
        prepare(&initial)
        state = Mutex(initial)
    }

    var requests: [Request] { state.withLock { $0.requests } }
    var pauses: [Duration] { state.withLock { $0.pauses } }

    func client(
        key: String = "ak_secret", pause: (@Sendable (Duration) async throws -> Void)? = nil
    ) -> ComposioClient {
        ComposioClient(
            key: Secret(key), send: { try self.answer($0) },
            pause: pause ?? { length in self.state.withLock { $0.pauses.append(length) } })
    }

    // MARK: Answers

    func answer(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        let prefix = "https://backend.composio.dev/api/v3.1/"
        guard url.absoluteString.hasPrefix(prefix), request.value(forHTTPHeaderField: "x-api-key") == "ak_secret" else {
            throw Unexpected(request: url.absoluteString)
        }
        let path = String(url.path().dropFirst("/api/v3.1/".count))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        var name = "\(request.httpMethod!) \(path)"
        var query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 })
        let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]

        let gmail = "https://gmail.googleapis.com/gmail/v1/users/me/"
        if name == "POST tools/execute/proxy" {
            guard body["method"] as? String == "GET", let endpoint = body["endpoint"] as? String,
                endpoint.hasPrefix(gmail)
            else { throw Unexpected(request: "\(body)") }
            name = "Gmail \(endpoint.dropFirst(gmail.count))"
            query = [:]
            for parameter in body["parameters"] as? [[String: String]] ?? [] where parameter["type"] == "query" {
                query[parameter["name"]!] = parameter["value"]
            }
        }

        return try state.withLock { state in
            state.requests.append(Request(name: name, query: query, body: request.httpBody))
            if let index = state.exceptions.firstIndex(where: { $0.request == name }) {
                let exception = state.exceptions.remove(at: index)
                if let error = exception.error { throw URLError(error) }
                return reply(url, exception.status, Data(exception.body.utf8), exception.headers)
            }
            if name.hasPrefix("Gmail ") {
                let account = body["connected_account_id"] as? String ?? ""
                guard let address = state.addresses[account], state.statuses[account] == "ACTIVE" else {
                    return reply(url, 400, Data(#"{"error":{"message":"Not active","status":400}}"#.utf8))
                }
                let (status, data) = gmailAnswer(String(name.dropFirst(6)), query, address: address, state)
                return try reply(url, 200, json(["data": data, "status": status, "headers": [String: String]()]))
            }
            return try composioAnswer(url, name, body, &state)
        }
    }

    private func gmailAnswer(_ path: String, _ query: [String: String], address: String, _ state: State) -> (Int, Any) {
        if path == "profile" { return (200, ["emailAddress": address, "messagesTotal": 3, "historyId": "1"]) }
        if path == "messages" {
            let start = Int(query["pageToken"] ?? "0")!
            let page = state.messages.dropFirst(start).prefix(state.pageSize)
            var answer: [String: Any] = ["resultSizeEstimate": 99]
            if !page.isEmpty { answer["messages"] = page.map { ["id": $0.id, "threadId": $0.id] } }
            if start + page.count < state.messages.count { answer["nextPageToken"] = String(start + page.count) }
            return (200, answer)
        }
        guard let message = state.messages.first(where: { path == "messages/\($0.id)" }) else {
            return (404, ["error": ["code": 404, "message": "Requested entity was not found."]])
        }
        var answer: [String: Any] = ["id": message.id, "internalDate": message.internalDate]
        if query["format"] == "raw" {
            answer["raw"] = Data(message.source.utf8).base64EncodedString()
                .replacing("+", with: "-").replacing("/", with: "_")
        } else if query["format"] == "metadata" {
            answer["payload"] = ["headers": message.headers.map { ["name": $0.name, "value": $0.value] }]
        }
        return (200, answer)
    }

    private func composioAnswer(_ url: URL, _ name: String, _ body: [String: Any], _ state: inout State) throws -> (
        Data, HTTPURLResponse
    ) {
        switch name {
        case "GET auth_configs":
            let items = state.authConfigs.map { ["id": $0.id, "name": $0.name, "status": "ENABLED"] }
            return try reply(url, 200, json(["items": items, "total_items": items.count]))
        case "POST auth_configs":
            let config = body["auth_config"] as? [String: Any] ?? [:]
            state.authConfigs.append(("ac_new", config["name"] as? String ?? ""))
            return try reply(
                url, 201, json(["toolkit": ["slug": "gmail"], "auth_config": ["id": "ac_new", "auth_scheme": "OAUTH2"]]))
        case "GET connected_accounts":
            let active = state.statuses.filter { $0.value == "ACTIVE" }.keys.sorted()
            return try reply(url, 200, json(["items": active.map { ["id": $0, "status": "ACTIVE"] }]))
        case "POST connected_accounts/link":
            guard let account = state.nextAccount else { throw Unexpected(request: name) }
            state.addresses[account.id] = account.address
            state.pending[account.id] = account.statuses
            return try reply(
                url, 201,
                json([
                    "link_token": "lk_1", "redirect_url": "https://connect.composio.dev/link/lk_1",
                    "expires_at": "2026-12-27T12:10:00.000Z", "connected_account_id": account.id,
                ]))
        default:
            let id = name.split(separator: "/").last.map(String.init) ?? ""
            if name == "GET connected_accounts/\(id)" {
                if let next = state.pending[id]?.first {
                    state.statuses[id] = next
                    state.pending[id]?.removeFirst()
                }
                return try reply(url, 200, json(["id": id, "status": state.statuses[id] ?? "FAILED"]))
            }
            if name == "DELETE connected_accounts/\(id)" {
                guard state.statuses.removeValue(forKey: id) != nil || state.pending.removeValue(forKey: id) != nil else {
                    return reply(url, 404, Data("{}".utf8))
                }
                return try reply(url, 200, json(["success": true]))
            }
            throw Unexpected(request: name)
        }
    }

    private func json(_ object: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: object) }

    private func reply(_ url: URL, _ status: Int, _ body: Data, _ headers: [String: String] = [:]) -> (
        Data, HTTPURLResponse
    ) {
        (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!)
    }
}
