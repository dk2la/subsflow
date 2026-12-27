import Foundation

/// A link that opens one Subscription in the app, such as `subsflow://subscription/<id>`. Reminders and widgets use
/// it, and it works on every device, because the id is the same everywhere.
public struct SubscriptionLink: Hashable, Sendable {
    /// Also registered in the app's Info.plist.
    public static let scheme = "subsflow"

    public let id: Subscription.ID

    public init(to id: Subscription.ID) { self.id = id }

    /// Nil if the URL doesn't lead to a Subscription.
    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == Self.scheme, url.host()?.lowercased() == "subscription",
            url.pathComponents.count == 2, let id = UUID(uuidString: url.lastPathComponent)
        else { return nil }
        self.id = id
    }

    public var url: URL { URL(string: "\(Self.scheme)://subscription/\(id.uuidString)")! }
}
