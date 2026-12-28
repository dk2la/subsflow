import Foundation

/// What reads Receipts during a Scan. The raw values are stored, so they never change.
public enum ReaderChoice: String, Hashable, Sendable {
    /// The model on the device. Nothing leaves it.
    case onDevice
    /// A model of the owner's choice, through OpenRouter.
    case openRouter
}

/// How this device reads Receipts. Nothing is sent anywhere unless the owner changes it.
///
/// Every device has its own, because each of them decides whether emails may leave that device, and because not every
/// device has a model of its own. The OpenRouter key isn't part of it: that is a secret, shared by all devices.
public struct ReadingSettings: Hashable, Sendable {
    public var reader: ReaderChoice
    /// The id of the OpenRouter model, such as `author/model`. Nil until the owner chooses one.
    public var model: String?
    /// Whether Receipts that the on-device model can't read go to OpenRouter by themselves during a Scan.
    public var sendsUnreadable: Bool

    public init(reader: ReaderChoice = .onDevice, model: String? = nil, sendsUnreadable: Bool = false) {
        self.reader = reader
        self.model = model
        self.sendsUnreadable = sendsUnreadable
    }
}

/// Where this device keeps its `ReadingSettings`. They must not sync, and what can't be read must become the default.
public protocol ReadingSettingsStorage: Sendable {
    func readingSettings() async -> ReadingSettings
    func save(_ settings: ReadingSettings) async
}

/// Keeps the settings as long as the process, for the Mac tool, tests and previews.
public actor InMemoryReadingSettings: ReadingSettingsStorage {
    private var settings = ReadingSettings()

    public init() {}

    public func readingSettings() -> ReadingSettings { settings }
    public func save(_ settings: ReadingSettings) { self.settings = settings }
}

/// A model the owner can choose.
public struct OpenRouterModel: Hashable, Sendable, Identifiable {
    /// Such as `author/model`.
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// OpenRouter, as the core uses it. Only the readers it makes are ever given an email.
public protocol OpenRouterService: Sendable {
    /// Throws `ReceiptReaderError` if the key can't be used.
    func check(_ key: Secret) async throws

    /// The models that can read Receipts and that the owner's OpenRouter account allows, in any order.
    func models(for key: Secret) async throws -> [OpenRouterModel]

    func reader(key: Secret, model: String) -> any ReceiptReader
}

/// For uses of the core without OpenRouter settings, such as the Mac tool.
public struct NoOpenRouter: OpenRouterService {
    private static let missing = ReceiptReaderError.notReady("OpenRouter can't be used here.")

    public init() {}

    public func check(_ key: Secret) throws { throw Self.missing }
    public func models(for key: Secret) throws -> [OpenRouterModel] { throw Self.missing }
    public func reader(key: Secret, model: String) -> any ReceiptReader { Reader() }

    private struct Reader: ReceiptReader {
        func checkReady() throws { throw NoOpenRouter.missing }
        func read(_ email: Email) throws -> ReadingResult { throw NoOpenRouter.missing }
    }
}

/// Why one unreadable Receipt wasn't sent to OpenRouter.
public enum SendingError: Error, Equatable {
    /// It isn't in the review list, such as after another device read it.
    case notUnreadable
    case emailIsGone
    /// The Receipt filter doesn't let it through.
    case notAReceipt
}

extension SendingError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notUnreadable: "This email is no longer waiting to be read."
        case .emailIsGone: "This email is no longer in the Mailbox."
        case .notAReceipt: "This email doesn't look like a Receipt, so it wasn't sent to OpenRouter."
        }
    }
}
