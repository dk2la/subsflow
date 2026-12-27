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
    /// The Findings whose Receipts are for it: the one it was confirmed from, and any others that belong to it. Empty
    /// if the owner entered it by hand.
    public var sources: [ItemSource]
    /// When the owner first decided what Receipts could change. The core keeps it.
    public var decisions: OwnerDecisions
    /// What the owner decided since, oldest first. In a stored Subscription `details` and `state` are the ones it started
    /// with, and these apply on top of them.
    public var changes: [OwnerChange] = []
    /// What it replaces, if the owner made it by merging others.
    public var merged: MergedSubscriptions?

    /// The Finding it was confirmed from.
    public var source: ItemSource? { sources.first }

    public init(
        id: UUID = UUID(), details: SubscriptionDetails, state: SubscriptionState = .active,
        reminders: ReminderChoices = ReminderChoices(), source: ItemSource? = nil,
        decisions: OwnerDecisions = OwnerDecisions()
    ) {
        self.id = id
        self.state = state
        self.details = details
        self.reminders = reminders
        sources = source.map { [$0] } ?? []
        self.decisions = decisions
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
