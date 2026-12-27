import Foundation
import SubsflowCore

/// Reads Receipts with a model the owner chose on OpenRouter, using the owner's API key.
///
/// Everything it is given leaves the device. A Scan only gives it emails that passed the Receipt filter.
///
/// Written against https://openrouter.ai/docs/api_reference/overview and the pages it links to.
public struct OpenRouterReceiptReader: ReceiptReader {
    typealias Send = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    typealias Wait = @Sendable (Duration) async throws -> Void

    private let key: OpenRouterKey
    private let model: String
    private let send: Send
    private let wait: Wait

    /// - Parameter model: a model id from https://openrouter.ai/models, such as `author/model`. It must
    ///   support structured outputs, which `checkReady()` verifies.
    public init(key: OpenRouterKey, model: String) {
        let session = OpenRouterSession()
        self.init(key: key, model: model, send: session.send, wait: { try await Task.sleep(for: $0) })
    }

    init(key: OpenRouterKey, model: String, send: @escaping Send, wait: @escaping Wait) {
        self.key = key
        self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        self.send = send
        self.wait = wait
    }

    /// Checks the key and the model with two requests that cost nothing. Neither carries any email.
    public func checkReady() async throws {
        do {
            let keyInfo = try await get("key", as: KeyInfo.self)
            guard keyInfo.is_management_key != true else {
                throw ReceiptReaderError.notReady(
                    "This is an OpenRouter management key, which can't read Receipts. Use a standard API key.")
            }
            if let remaining = keyInfo.limit_remaining, remaining <= 0, !model.hasSuffix(":free") {
                throw ReceiptReaderError.notReady(Self.spent)
            }
            let modelInfo = try await get("model/\(model)", as: ModelInfo.self)
            guard modelInfo.supported_parameters.contains("structured_outputs") else {
                throw ReceiptReaderError.notReady(
                    "This OpenRouter model doesn't support structured outputs. Choose one from https://openrouter.ai/models?supported_parameters=structured_outputs"
                )
            }
        } catch let failure as OpenRouterFailure {
            throw ReceiptReaderError.notReady(
                failure.concernsOneEmail
                    ? "OpenRouter couldn't check the key and model. Try again later." : failure.message)
        }
    }

    public func read(_ email: Email) async throws -> ReadingResult {
        guard email.text.contains(where: { !$0.isWhitespace }) else {
            return .couldNotRead(reason: "The email has no text. The details may be in an attachment or an image.")
        }
        do {
            var request = try request(to: "chat/completions")
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body(for: email), options: .sortedKeys)
            let receipt = try await perform(request, Self.receipt(from:))
            return receipt.result(receivedOn: email.header.date)
        } catch let failure as OpenRouterFailure {
            if failure.concernsOneEmail { return .couldNotRead(reason: failure.message) }
            throw ReceiptReaderError.notReady(failure.message)
        }
    }

    // MARK: Requests

    private func body(for email: Email) throws -> [String: Any] {
        [
            "model": model,
            "messages": [
                ["role": "system", "content": ExtractedReceipt.instructions],
                // Receipts are short once markup is removed. The limit keeps an odd one from costing a lot.
                ["role": "user", "content": ExtractedReceipt.prompt(for: email, maximumLength: 40_000)],
            ],
            "response_format": [
                "type": "json_schema",
                "json_schema": ["name": "receipt", "strict": true, "schema": try ExtractedReceipt.strictSchema()],
            ],
            // Only providers that honour the schema and don't store or train on what they receive.
            "provider": ["require_parameters": true, "data_collection": "deny"],
        ]
    }

    private func get<Value: Decodable>(_ path: String, as type: Value.Type) async throws -> Value {
        try await perform(try request(to: path)) { data in
            guard let answer = try? JSONDecoder().decode(Envelope<Value>.self, from: data) else {
                throw OpenRouterFailure.unexpectedAnswer
            }
            return answer.data
        }
    }

    /// A mistyped key or model stops here: what was typed could be another service's password.
    private func request(to path: String) throws -> URLRequest {
        guard key.value.wholeMatch(of: /sk-or-[A-Za-z0-9_\-]+/) != nil else {
            throw ReceiptReaderError.notReady(
                "This isn't an OpenRouter API key, which starts with \"sk-or-\". Create one at https://openrouter.ai/keys")
        }
        guard model.wholeMatch(of: /[A-Za-z0-9._~\-]+\/[A-Za-z0-9._:\-]+/) != nil,
            let url = URL(string: "https://openrouter.ai/api/v1/\(path)")
        else {
            throw ReceiptReaderError.notReady(
                "Write the OpenRouter model as author/model, as shown on https://openrouter.ai/models")
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(key.value)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// Sends a request, trying again after a temporary failure.
    private func perform<Value>(_ request: URLRequest, _ decode: (Data) throws -> Value) async throws -> Value {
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

    // MARK: Answers

    private static func receipt(from data: Data) throws -> ExtractedReceipt {
        guard let completion = try? JSONDecoder().decode(ChatCompletion.self, from: data) else {
            throw OpenRouterFailure.unexpectedAnswer
        }
        let choice = completion.choices.first
        if choice?.finish_reason == "content_filter" || choice?.message?.refusal?.isEmpty == false {
            throw OpenRouterFailure.declined
        }
        if choice?.finish_reason == "length" {
            throw OpenRouterFailure(message: "The OpenRouter model's answer was cut off.", concernsOneEmail: true)
        }
        guard let content = choice?.message?.content, !content.isEmpty else {
            throw OpenRouterFailure(
                message: "The OpenRouter model gave no answer.", concernsOneEmail: true, isTemporary: true)
        }
        // Not every provider enforces the schema, and some models wrap their JSON in a code block.
        guard let start = content.firstIndex(of: "{"), let end = content.lastIndex(of: "}"), start < end,
            let receipt = try? JSONDecoder().decode(ExtractedReceipt.self, from: Data(content[start...end].utf8))
        else {
            throw OpenRouterFailure(
                message: "The OpenRouter model's answer wasn't in the expected form.", concernsOneEmail: true)
        }
        return receipt
    }

    static let spent =
        "The OpenRouter credits or spending limit are used up. Check them at https://openrouter.ai/settings/credits"

    private struct Envelope<Value: Decodable>: Decodable {
        var data: Value
    }

    private struct KeyInfo: Decodable {
        var is_management_key: Bool?
        var limit_remaining: Double?
    }

    private struct ModelInfo: Decodable {
        var supported_parameters: [String]
    }

    private struct ChatCompletion: Decodable {
        struct Choice: Decodable {
            var finish_reason: String?
            var message: Message?
        }
        struct Message: Decodable {
            var content: String?
            var refusal: String?
        }
        var choices: [Choice]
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
