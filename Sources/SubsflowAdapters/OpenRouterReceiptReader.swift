import Foundation
import SubsflowCore

/// Reads Receipts with a model the owner chose on OpenRouter, using the owner's API key.
///
/// Everything it is given leaves the device. A Scan only gives it emails that passed the Receipt filter.
///
/// Written against https://openrouter.ai/docs/api_reference/overview and the pages it links to.
public struct OpenRouterReceiptReader: ReceiptReader {
    private let requests: OpenRouterRequests
    private let model: String

    /// - Parameter model: a model id from https://openrouter.ai/models, such as `author/model`. It must
    ///   support structured outputs, which `checkReady()` verifies.
    public init(key: OpenRouterKey, model: String) {
        self.init(requests: OpenRouterRequests(key: key), model: model)
    }

    init(requests: OpenRouterRequests, model: String) {
        self.requests = requests
        self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Checks the key and the model with two requests that cost nothing. Neither carries any email.
    public func checkReady() async throws {
        try checkModelName()
        do {
            let keyInfo = try await requests.checkKey()
            if let remaining = keyInfo.limit_remaining, remaining <= 0, !model.hasSuffix(":free") {
                throw ReceiptReaderError.notReady(Self.spent)
            }
            let modelInfo = try await requests.get("model/\(model)", as: ModelInfo.self)
            guard modelInfo.supported_parameters.contains("structured_outputs") else {
                throw ReceiptReaderError.notReady(
                    "This OpenRouter model doesn't support structured outputs. Choose one from https://openrouter.ai/models?supported_parameters=structured_outputs"
                )
            }
        } catch let failure as OpenRouterFailure {
            throw failure.withoutEmail("OpenRouter couldn't check the key and model. Try again later.")
        }
    }

    public func read(_ email: Email) async throws -> ReadingResult {
        guard email.text.contains(where: { !$0.isWhitespace }) else {
            return .couldNotRead(reason: "The email has no text. The details may be in an attachment or an image.")
        }
        try checkModelName()
        do {
            var request = try requests.request(to: "chat/completions")
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body(for: email), options: .sortedKeys)
            let receipt = try await requests.perform(request, Self.receipt(from:))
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

    /// A mistyped model stops here, before it becomes part of an address.
    private func checkModelName() throws {
        guard model.wholeMatch(of: /[A-Za-z0-9._~\-]+\/[A-Za-z0-9._:\-]+/) != nil else {
            throw ReceiptReaderError.notReady(
                "Write the OpenRouter model as author/model, as shown on https://openrouter.ai/models")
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
