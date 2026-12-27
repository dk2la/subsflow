#if DEBUG
import SubsflowCore

/// A made-up OpenRouter, used only together with the made-up Mailboxes. It accepts any key except `wrong`, reads one of
/// the two Receipts that the made-up on-device reader can't, and fails on the other.
struct FakeOpenRouter: OpenRouterService {
    func check(_ key: Secret) async throws {
        try await Task.sleep(for: .milliseconds(500))
        if key.value == "wrong" { throw ReceiptReaderError.notReady("OpenRouter refused the API key.") }
    }

    func models(for key: Secret) async throws -> [OpenRouterModel] {
        try await check(key)
        return (1...40).map { OpenRouterModel(id: "example/reader-\($0)", name: "Example: Reader \($0)") }
    }

    func reader(key: Secret, model: String) -> any ReceiptReader { Reader() }

    private struct Reader: ReceiptReader {
        func checkReady() {}

        func read(_ email: Email) async throws -> ReadingResult {
            try await Task.sleep(for: .seconds(1))
            let result = try await FakeReceiptReader().read(email)
            guard case .couldNotRead = result else { return result }
            guard email.header.subject == FakeEmail.thai else {
                throw ReceiptReaderError.notReady("OpenRouter couldn't be reached. Check the internet connection.")
            }
            return .items([
                ReceiptItem(
                    service: "Thai Radio", kind: .subscription, price: Money(149, "THB"), renewal: .init(1, .month))
            ])
        }
    }
}
#endif
