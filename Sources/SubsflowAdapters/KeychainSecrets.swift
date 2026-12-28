import Foundation
import Security
import SubsflowCore

/// Keeps passwords and keys in the Keychain, synced between the owner's devices through iCloud Keychain.
///
/// It uses only the Keychain that syncs, which an app can reach only when it is signed with its entitlement. In
/// an unsigned build saving throws, and nothing is kept anywhere else. With iCloud Keychain turned off, a
/// secret stays on the device it was entered on.
public struct KeychainSecrets: SecretStorage {
    private let service: String

    /// - Parameter service: groups the items. It must be the same on every device.
    public init(service: String = "Subsflow") { self.service = service }

    public func secret(_ key: SecretKey) throws -> Secret? {
        var query = item(key)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data else { throw KeychainError.failed(errSecDecode) }
        return Secret(String(decoding: data, as: UTF8.self))
    }

    public func save(_ secret: Secret, for key: SecretKey) throws {
        let value: [CFString: Any] = [
            kSecValueData: Data(secret.value.utf8),
            // Lets a Scan in the background read it while the iPhone is locked.
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemUpdate(item(key) as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            try check(SecItemAdd(item(key).merging(value) { $1 } as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    public func remove(_ key: SecretKey) throws {
        let status = SecItemDelete(item(key) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func item(_ key: SecretKey) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key.name,
            kSecAttrSynchronizable: true,
            kSecUseDataProtectionKeychain: true,
        ]
    }

    private func check(_ status: OSStatus) throws {
        switch status {
        case errSecSuccess: return
        case errSecMissingEntitlement: throw KeychainError.notSigned
        // In the background, before the owner has unlocked the device for the first time.
        case errSecInteractionNotAllowed: throw SecretsLocked()
        default: throw KeychainError.failed(status)
        }
    }
}

public enum KeychainError: Error, Equatable {
    /// This build isn't signed in a way that gives it the Keychain.
    case notSigned
    case failed(OSStatus)
}

extension KeychainError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notSigned:
            """
            This build of Subsflow can't use iCloud Keychain, because it isn't signed for it. Nothing was saved. \
            Passwords and keys are kept only in the Keychain, so this needs a signed build.
            """
        case .failed(let status):
            "The Keychain couldn't be used: "
                + (SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")
        }
    }
}
