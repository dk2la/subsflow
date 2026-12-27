import Foundation

/// A password or key. It can't be printed by accident.
public struct Secret: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let value: String

    public init(_ value: String) { self.value = value }

    /// Without spaces and line breaks around it, which are easily copied along.
    public var trimmed: Secret { Secret(value.trimmingCharacters(in: .whitespacesAndNewlines)) }

    public var description: String { "<hidden>" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// What a secret is for.
public enum SecretKey: Hashable, Sendable {
    /// The app password of the Mailbox with this address.
    case appPassword(String)
    /// The API key of the owner's Composio project, for every Mailbox connected through it.
    case composioKey
    /// The owner's OpenRouter API key.
    case openRouterKey

    /// Identifies the secret where it is kept, so it never changes.
    public var name: String {
        switch self {
        case .appPassword(let address): "app-password/\(address)"
        case .composioKey: "composio-key"
        case .openRouterKey: "openrouter-key"
        }
    }
}

/// The passwords and keys can't be read at the moment, such as while the device is locked. Thrown by `SecretStorage`.
public struct SecretsLocked: Error, Equatable, LocalizedError {
    public init() {}

    public var errorDescription: String? {
        "The Keychain is locked. Subsflow can use it again once this device has been unlocked."
    }
}

/// Where passwords and keys are kept: in the app, only the Keychain. They never go into `Storage`.
///
/// Saving must either keep the secret in the right place or throw. It must never keep it somewhere else.
public protocol SecretStorage: Sendable {
    /// Nil if this device has none.
    func secret(_ key: SecretKey) async throws -> Secret?

    /// Replaces any earlier secret for the same purpose.
    func save(_ secret: Secret, for key: SecretKey) async throws

    /// Does nothing if there is none.
    func remove(_ key: SecretKey) async throws
}

/// Keeps secrets as long as the process, for tests and previews.
public actor InMemorySecrets: SecretStorage {
    private var secrets: [SecretKey: Secret] = [:]

    public init() {}

    public func secret(_ key: SecretKey) -> Secret? { secrets[key] }
    public func save(_ secret: Secret, for key: SecretKey) { secrets[key] = secret }
    public func remove(_ key: SecretKey) { secrets[key] = nil }
}
