import Foundation
import SubsflowCore

/// OpenRouter with the owner's own key. Checking a key and listing models sends no email.
public struct OpenRouter: OpenRouterService {
    private let send: OpenRouterRequests.Send
    private let wait: OpenRouterRequests.Wait

    public init() {
        let session = PrivateSession()
        self.init(send: session.send, wait: { try await Task.sleep(for: $0) })
    }

    init(send: @escaping OpenRouterRequests.Send, wait: @escaping OpenRouterRequests.Wait) {
        self.send = send
        self.wait = wait
    }

    public func check(_ key: Secret) async throws {
        do {
            _ = try await requests(key).checkKey()
        } catch let failure as OpenRouterFailure {
            throw failure.withoutEmail("OpenRouter couldn't check the key. Try again later.")
        }
    }

    /// OpenRouter leaves out what the owner's privacy settings there exclude. Some of the rest may still have no provider
    /// that doesn't store data, which only shows once a Receipt is sent.
    public func models(for key: Secret) async throws -> [OpenRouterModel] {
        struct Model: Decodable {
            var id: String
            var name: String
            var supported_parameters: [String]?
        }
        do {
            return try await requests(key).get("models/user", as: [Model].self)
                .filter { $0.supported_parameters?.contains("structured_outputs") == true }
                .map { OpenRouterModel(id: $0.id, name: $0.name) }
        } catch let failure as OpenRouterFailure {
            throw failure.withoutEmail("OpenRouter couldn't list its models. Try again later.")
        }
    }

    public func reader(key: Secret, model: String) -> any ReceiptReader {
        OpenRouterReceiptReader(requests: requests(key), model: model)
    }

    private func requests(_ key: Secret) -> OpenRouterRequests {
        OpenRouterRequests(key: OpenRouterKey(key.value), send: send, wait: wait)
    }
}
