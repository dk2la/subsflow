import Foundation

/// A tracked Subscription.
public struct Subscription: Hashable, Sendable, Identifiable {
    /// Never changes, and is the same on every device.
    public let id: UUID
    /// What the owner can edit. Anything only the core changes belongs next to it, not in it, so that saving
    /// an edit never overwrites it.
    public var details: SubscriptionDetails

    public init(id: UUID = UUID(), details: SubscriptionDetails) {
        self.id = id
        self.details = details
    }
}

/// The details of a Subscription that the owner enters and edits.
public struct SubscriptionDetails: Hashable, Sendable {
    public var name: String
    /// The price of one renewal.
    public var price: Money
    public var renewal: RenewalSchedule
    public var category: Category

    public init(name: String, price: Money, renewal: RenewalSchedule, category: Category) {
        self.name = name
        self.price = price
        self.renewal = renewal
        self.category = category
    }
}
