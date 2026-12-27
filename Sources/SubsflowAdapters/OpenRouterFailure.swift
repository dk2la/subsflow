import Foundation

/// Why a request to OpenRouter failed, in our own words: OpenRouter's messages can quote the email.
///
/// See https://openrouter.ai/docs/api_reference/errors-and-debugging
struct OpenRouterFailure: Error {
    var message: String
    /// Whether another email could still be read.
    var concernsOneEmail = false
    var isTemporary = false
    /// How long OpenRouter asks to wait.
    var retryAfter: Duration?

    static let unexpectedAnswer = OpenRouterFailure(message: "OpenRouter answered in an unexpected way. Try again later.")
    static let declined = OpenRouterFailure(
        message: "OpenRouter or its model declined to read this email.", concernsOneEmail: true)
    private static let tookTooLong = OpenRouterFailure(
        message: "The OpenRouter model took too long to answer.", concernsOneEmail: true, isTemporary: true)
}

extension OpenRouterFailure {
    init(_ error: URLError) {
        self = OpenRouterFailure(
            message: "OpenRouter couldn't be reached. Check the internet connection.", isTemporary: true)
        if error.code == .timedOut {
            self = .tookTooLong
            // We already waited for minutes, and the model may have charged for its work.
            isTemporary = false
        }
    }

    /// Nil if the request succeeded. A failure while the model was answering comes with status 200 and an
    /// error in the body.
    init?(_ data: Data, _ response: HTTPURLResponse) {
        let body = try? JSONDecoder().decode(Body.self, from: data)
        let error = body?.error ?? body?.choices?.first?.error
        let isOK = (200..<300).contains(response.statusCode)
        if isOK, error == nil { return nil }
        let status = isOK ? error?.code ?? 500 : response.statusCode
        let limit = error?.metadata?.limit_source

        switch status {
        case 401:
            message = "OpenRouter refused the API key. Check it at https://openrouter.ai/keys"
        case 402:
            message = OpenRouterReceiptReader.spent
            // Too much running at once, rather than nothing left.
            isTemporary = limit == "openrouter_in_flight_budget"
        case 403 where limit != nil:
            message = OpenRouterReceiptReader.spent
        case 403:
            self = .declined
        case 404:
            message =
                "OpenRouter doesn't have this model, or no provider of it supports structured outputs without storing data. Choose another model."
        case 408, 504, 524:
            self = .tookTooLong
        case 429:
            message = "OpenRouter is limiting requests. Try again later."
            isTemporary = response.value(forHTTPHeaderField: "X-Should-Retry") != "false"
        case 500...:
            message = "OpenRouter or the model's provider isn't available at the moment. Try again later."
            isTemporary = true
        case 400 where error?.metadata?.error_type == "context_length_exceeded", 413:
            message = "The email is too long for the OpenRouter model."
            concernsOneEmail = true
        case 400..<500:
            message = "OpenRouter couldn't process this email (error \(status))."
            concernsOneEmail = true
        default:
            self = .unexpectedAnswer
        }
        retryAfter = Self.retryAfter(response)
    }

    private static func retryAfter(_ response: HTTPURLResponse) -> Duration? {
        if let seconds = response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init), seconds > 0 {
            return .seconds(min(seconds, 86_400))
        }
        if let milliseconds = response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(Double.init) {
            return .seconds(min(max(milliseconds / 1_000 - Date().timeIntervalSince1970, 1), 86_400))
        }
        return nil
    }

    private struct Body: Decodable {
        struct Failure: Decodable {
            var code: Int?
            var metadata: Metadata?

            enum CodingKeys: CodingKey { case code, metadata }

            /// Whatever its details look like, an error stays an error.
            init(from decoder: any Decoder) throws {
                let values = try? decoder.container(keyedBy: CodingKeys.self)
                code = try? values?.decode(Int.self, forKey: .code)
                metadata = try? values?.decode(Metadata.self, forKey: .metadata)
            }
        }
        struct Metadata: Decodable {
            var error_type: String?
            var limit_source: String?
        }
        struct Choice: Decodable {
            var error: Failure?
        }
        var error: Failure?
        var choices: [Choice]?
    }
}
