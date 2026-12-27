import Foundation
import SubsflowCore

/// Requests to OpenRouter's API with one key.
struct OpenRouterRequests: Sendable {
    typealias Send = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    typealias Wait = @Sendable (Duration) async throws -> Void

    struct KeyInfo: Decodable {
        var is_management_key: Bool?
        var limit_remaining: Double?
    }

    private struct Envelope<Value: Decodable>: Decodable {
        var data: Value
    }

    private let key: OpenRouterKey
    private let send: Send
    private let wait: Wait

    init(key: OpenRouterKey) {
        let session = PrivateSession()
        self.init(key: key, send: session.send, wait: { try await Task.sleep(for: $0) })
    }

    init(key: OpenRouterKey, send: @escaping Send, wait: @escaping Wait) {
        self.key = key
        self.send = send
        self.wait = wait
    }

    /// Asks about the key itself, which costs nothing.
    func checkKey() async throws -> KeyInfo {
        let info = try await get("key", as: KeyInfo.self)
        guard info.is_management_key != true else {
            throw ReceiptReaderError.notReady(
                "This is an OpenRouter management key, which can't read Receipts. Use a standard API key.")
        }
        return info
    }

    func get<Value: Decodable>(_ path: String, as type: Value.Type) async throws -> Value {
        try await perform(try request(to: path)) { data in
            guard let answer = try? JSONDecoder().decode(Envelope<Value>.self, from: data) else {
                throw OpenRouterFailure.unexpectedAnswer
            }
            return answer.data
        }
    }

    /// A mistyped key stops here: what was typed could be another service's password.
    func request(to path: String) throws -> URLRequest {
        guard key.value.wholeMatch(of: /sk-or-[A-Za-z0-9_\-]+/) != nil else {
            throw ReceiptReaderError.notReady(
                "This isn't an OpenRouter API key, which starts with \"sk-or-\". Create one at https://openrouter.ai/keys")
        }
        guard let url = URL(string: "https://openrouter.ai/api/v1/\(path)") else {
            throw OpenRouterFailure.unexpectedAnswer
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(key.value)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// Sends a request, trying again after a temporary failure.
    func perform<Value>(_ request: URLRequest, _ decode: (Data) throws -> Value) async throws -> Value {
        var attempt = 1
        while true {
            do {
                let (data, response) = try await send(request)
                if let failure = OpenRouterFailure(data, response) { throw failure }
                return try decode(data)
            } catch let failure as OpenRouterFailure {
                let delay = failure.retryAfter ?? .seconds(2 << attempt)
                guard failure.isTemporary, attempt < 3, delay <= .seconds(60) else { throw failure }
                try await wait(delay)
            } catch let error as URLError {
                if error.code == .cancelled || Task.isCancelled { throw CancellationError() }
                let failure = OpenRouterFailure(error)
                guard failure.isTemporary, attempt < 3 else { throw failure }
                try await wait(.seconds(2 << attempt))
            }
            attempt += 1
        }
    }
}

extension OpenRouterFailure {
    /// The failure of a request that carried no email.
    /// - Parameter message: said instead of the usual text when that would speak of an email.
    func withoutEmail(_ message: String) -> ReceiptReaderError {
        .notReady(concernsOneEmail ? message : self.message)
    }
}

/// An OpenRouter API key. It can't be printed by accident.
public struct OpenRouterKey: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let value: String

    public init(_ text: String) { value = text.trimmingCharacters(in: .whitespacesAndNewlines) }

    public var description: String { "<OpenRouter key>" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
