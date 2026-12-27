import Foundation
import SubsflowCore

/// Keeps how this device reads Receipts in its user defaults, which don't sync.
public struct DeviceReadingSettings: ReadingSettingsStorage {
    private let suiteName: String?

    /// - Parameter suiteName: nil for the app's own defaults.
    public init(suiteName: String? = nil) { self.suiteName = suiteName }

    private var defaults: UserDefaults { suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    // Stored, so they never change.
    private static let reader = "receiptReader"
    private static let model = "openRouterModel"
    private static let sendsUnreadable = "unreadableReceiptsGoToOpenRouter"

    public func readingSettings() -> ReadingSettings {
        let defaults = defaults
        return ReadingSettings(
            reader: defaults.string(forKey: Self.reader).flatMap(ReaderChoice.init(rawValue:)) ?? .onDevice,
            model: defaults.string(forKey: Self.model),
            sendsUnreadable: defaults.object(forKey: Self.sendsUnreadable) as? Bool ?? false)
    }

    public func save(_ settings: ReadingSettings) {
        let defaults = defaults
        defaults.set(settings.reader.rawValue, forKey: Self.reader)
        defaults.set(settings.model, forKey: Self.model)
        defaults.set(settings.sendsUnreadable, forKey: Self.sendsUnreadable)
    }
}
