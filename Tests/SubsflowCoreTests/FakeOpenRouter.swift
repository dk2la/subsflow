import Foundation
import Synchronization
import SubsflowCore

/// A made-up OpenRouter that remembers every email it was sent.
final class FakeOpenRouter: OpenRouterService {
    static let key = Secret("made-up key")
    static let refused = ReceiptReaderError.notReady("OpenRouter refused the API key.")

    /// Reads the emails it is sent.
    let reader: FakeReader
    private let models = Mutex<[String]>([])

    init(_ reader: FakeReader = FakeReader(.items([.streamly()]))) { self.reader = reader }

    /// The emails that left the device.
    var receivedIDs: [GmailMessageID] { reader.seenIDs }
    /// The model asked each time.
    var askedModels: [String] { models.withLock { $0 } }

    func check(_ key: Secret) throws { if key.value != Self.key.value { throw Self.refused } }

    func models(for key: Secret) throws -> [OpenRouterModel] {
        try check(key)
        return [OpenRouterModel(id: "example/small", name: "Small"), OpenRouterModel(id: "example/large", name: "Large")]
    }

    func reader(key: Secret, model: String) -> any ReceiptReader {
        models.withLock { $0.append(model) }
        return key.value == Self.key.value ? reader : FakeReader(notReady: Self.refused, failOnCall: 1)
    }
}

/// Cannot be read on this device, and is read by OpenRouter.
let thaiReceipt = message(1, "ใบเสร็จของคุณ", text: "ชำระเงิน ฿99")
let thaiIsUnsupported = ReadingResult.couldNotRead(reason: "Thai isn't supported.")

/// An owner with one connected Mailbox, whose on-device reader can't read anything unless told otherwise.
struct OpenRouterOwner {
    let onDevice: FakeReader
    let openRouter: FakeOpenRouter
    let gmail: FakeGmail
    let secrets = InMemorySecrets()
    let storage: InMemoryStorage
    let core: Subsflow

    init(
        _ messages: [FakeMailbox.Message] = [thaiReceipt], onDevice: FakeReader = FakeReader(thaiIsUnsupported),
        openRouter: FakeReader = FakeReader(.items([.streamly()])), storage: InMemoryStorage = InMemoryStorage()
    ) async throws {
        self.onDevice = onDevice
        self.openRouter = FakeOpenRouter(openRouter)
        gmail = FakeGmail(["owner@example.com": messages])
        self.storage = storage
        core = Subsflow(
            reader: onDevice, storage: storage, connector: gmail, secrets: secrets, openRouter: self.openRouter,
            readingSettings: InMemoryReadingSettings(), now: { now }, timeZone: { .gmt })
        try await core.connect("owner@example.com", appPassword: Secret("abcd efgh"))
    }

    /// Adds the key and chooses a model, which allows nothing by itself.
    func setUpOpenRouter() async throws {
        try await core.saveOpenRouterKey(FakeOpenRouter.key)
        await core.chooseOpenRouterModel("example/small")
    }

    @discardableResult func scan() async throws -> ScanReport {
        try await core.scan("owner@example.com", .last(days: 30))
    }
}
