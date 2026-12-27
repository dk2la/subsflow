import Foundation
import SubsflowCore
import Synchronization

@testable import SubsflowAdapters

/// A made-up OpenRouter that answers as its documentation describes. No request leaves the Mac.
final class ScriptedOpenRouter: Sendable {
    struct Reply {
        var status = 200
        var headers: [String: String] = [:]
        var body = "{}"
        var error: URLError?
    }

    private struct State {
        var replies: [String: [Reply]]
        var requests: [URLRequest] = []
        var waits: [Duration] = []
    }

    static let key = "sk-or-v1-made-up-key"
    static let model = "example/reader-1"

    private let state: Mutex<State>

    /// The last reply of each list is repeated.
    init(
        key: [Reply] = [Reply(body: #"{"data":{"is_management_key":false,"limit_remaining":null}}"#)],
        model: [Reply] = [Reply(body: #"{"data":{"id":"example/reader-1","supported_parameters":["structured_outputs"]}}"#)],
        models: [Reply] = [], chat: [Reply] = []
    ) {
        state = Mutex(
            State(replies: [
                "/api/v1/key": key, "/api/v1/model/example/reader-1": model, "/api/v1/chat/completions": chat,
                "/api/v1/models/user": models,
            ]))
    }

    var requests: [URLRequest] { state.withLock { $0.requests } }
    var chats: [URLRequest] { requests.filter { $0.url?.path == "/api/v1/chat/completions" } }
    var waits: [Duration] { state.withLock { $0.waits } }

    func reader(key: String = key, model: String = model) -> OpenRouterReceiptReader {
        OpenRouterReceiptReader(
            requests: OpenRouterRequests(
                key: OpenRouterKey(key), send: { try self.answer($0) },
                wait: { duration in self.state.withLock { $0.waits.append(duration) } }), model: model)
    }

    func service() -> OpenRouter {
        OpenRouter(
            send: { try self.answer($0) }, wait: { duration in self.state.withLock { $0.waits.append(duration) } })
    }

    private func answer(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        let reply = try state.withLock { state in
            state.requests.append(request)
            let path = request.url!.path
            guard let replies = state.replies[path], let next = replies.first else { throw URLError(.badURL) }
            if replies.count > 1 { state.replies[path]!.removeFirst() }
            return next
        }
        if let error = reply.error { throw error }
        return (
            Data(reply.body.utf8),
            HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: reply.headers)!
        )
    }
}

extension ScriptedOpenRouter.Reply {
    /// A finished chat completion whose message is this text.
    static func answer(_ content: String?, finish: String = "stop", refusal: String? = nil) -> Self {
        let message: [String: Any] = [
            "role": "assistant", "content": content as Any? ?? NSNull(), "refusal": refusal as Any? ?? NSNull(),
        ]
        let body: [String: Any] = [
            "id": "gen-1", "object": "chat.completion", "created": 1, "model": "example/reader-1",
            "system_fingerprint": NSNull(),
            "choices": [["index": 0, "finish_reason": finish, "message": message]],
        ]
        return .init(body: String(decoding: try! JSONSerialization.data(withJSONObject: body), as: UTF8.self))
    }

    /// An error in the documented shape. The message quotes the email, as moderation errors do.
    static func failure(
        _ status: Int, type: String? = nil, limit: String? = nil, headers: [String: String] = [:], httpStatus: Int? = nil
    ) -> Self {
        var metadata: [String: Any] = ["flagged_input": "SECRET EMAIL TEXT"]
        metadata["error_type"] = type
        metadata["limit_source"] = limit
        let error: [String: Any] = ["code": status, "message": "Flagged: SECRET EMAIL TEXT", "metadata": metadata]
        return .init(
            status: httpStatus ?? status, headers: headers,
            body: String(decoding: try! JSONSerialization.data(withJSONObject: ["error": error]), as: UTF8.self))
    }
}

/// A made-up Mailbox held in memory.
struct FakeMailbox: Mailbox {
    var address = "owner@example.com"
    var emails: [Email]

    func headers(in range: DateInterval) async throws -> [EmailHeader] { emails.map(\.header) }
    func text(of id: GmailMessageID) async throws -> String? { emails.first { $0.header.id == id }?.text }
}

func email(_ id: UInt64, from sender: String = "Streamly <billing@streamly.example>", _ subject: String, _ text: String)
    -> Email
{
    Email(
        header: EmailHeader(
            id: GmailMessageID(id), sender: sender, subject: subject,
            date: try! Date("2026-12-20T08:00:00Z", strategy: .iso8601)),
        text: text)
}

let december = ScanRange.between(
    DateInterval(
        start: try! Date("2026-12-01T00:00:00Z", strategy: .iso8601),
        end: try! Date("2027-01-01T00:00:00Z", strategy: .iso8601)))
