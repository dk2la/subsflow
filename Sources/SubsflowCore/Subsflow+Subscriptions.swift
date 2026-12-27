import Foundation

extension Subsflow {
    /// The day it is for the owner now.
    public var today: CalendarDay { CalendarDay(now(), in: timeZone()) }

    /// Every tracked Subscription as it stands today, ready to be sorted, filtered and searched.
    public func subscriptions() async throws -> SubscriptionList {
        SubscriptionList(try await reconciled().subscriptions.map(\.subscription))
    }

    /// Starts tracking a Subscription the owner entered by hand.
    @discardableResult
    public func add(_ details: SubscriptionDetails, state: SubscriptionState = .active) async throws -> Subscription {
        let subscription = Subscription(
            details: try details.checked(today: today), state: state, decisions: OwnerDecisions(on: decisionDay))
        try await storage.save(subscription)
        await record(UndoableChange(.added, [subscription.id])) { try await $0.deleteSubscription(subscription.id) }
        return subscription
    }

    /// Replaces the details of a tracked Subscription.
    public func edit(_ id: Subscription.ID, _ details: SubscriptionDetails) async throws {
        let change = try await update(id) { subscription, today in
            subscription.details = try details.checked(today: today, replacing: subscription.details)
        }
        await record(.edited, [change])
    }
}

public enum SubscriptionError: Error, Equatable {
    case notFound
    case invalid(Set<SubscriptionDetails.Problem>)
}

extension SubscriptionError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notFound: "This Subscription no longer exists."
        case .invalid: "Some details are missing or can't be right."
        }
    }
}
