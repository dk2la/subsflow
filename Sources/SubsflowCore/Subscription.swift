import Foundation

/// A tracked Subscription.
public struct Subscription: Hashable, Sendable, Identifiable {
    /// Never changes, and is the same on every device.
    public let id: UUID
    /// What the owner can edit. Anything only the core changes belongs next to it, not in it, so that saving
    /// an edit never overwrites it.
    public var details: SubscriptionDetails
    public var state: SubscriptionState
    public var reminders: ReminderChoices
    /// The Finding it was confirmed from. Nil if the owner entered it by hand.
    public var source: ItemSource?

    public init(
        id: UUID = UUID(), details: SubscriptionDetails, state: SubscriptionState = .active,
        reminders: ReminderChoices = ReminderChoices(), source: ItemSource? = nil
    ) {
        self.id = id
        self.state = state
        self.details = details
        self.reminders = reminders
        self.source = source
    }
}

/// The details of a Subscription that the owner enters and edits.
public struct SubscriptionDetails: Hashable, Sendable {
    public var name: String
    /// The price of one renewal. For a Trial, the regular price it converts to.
    public var price: Money
    /// Its next date is the day a Trial ends and the last usable day of a Cancelled Subscription.
    public var renewal: RenewalSchedule
    public var category: Category
    public var cancellationLink: CancellationLink

    public init(
        name: String, price: Money, renewal: RenewalSchedule, category: Category,
        cancellationLink: CancellationLink = .known
    ) {
        self.name = name
        self.price = price
        self.renewal = renewal
        self.category = category
        self.cancellationLink = cancellationLink
    }
}
