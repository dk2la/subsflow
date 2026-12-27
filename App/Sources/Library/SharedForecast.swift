import Foundation
import SubsflowCore

/// The file in which the app leaves the next renewals for its widget. The widget only reads it, and never opens the
/// owner's data: a second process on a store that syncs could disturb it.
nonisolated struct SharedForecast {
    static let widgetKind = "NextRenewals"

    private let url: URL

    /// Nil if this build isn't signed for an App Group, so the app and the widget can't share anything.
    init?() {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "SubsflowAppGroup") as? String, !group.isEmpty,
            let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return nil }
        url = folder.appending(path: "NextRenewals.json")
    }

    func read() throws -> RenewalForecast {
        try JSONDecoder().decode(RenewalForecast.self, from: Data(contentsOf: url))
    }

    func write(_ forecast: RenewalForecast) throws {
        // The widget also has to read it while the iPhone is locked.
        try JSONEncoder().encode(forecast)
            .write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
