import Foundation

extension Subsflow {
    /// The day it is for the owner now.
    public var today: CalendarDay { CalendarDay(now(), in: timeZone()) }

    /// Every tracked Subscription, ready to be sorted, filtered and searched.
    public func subscriptions() async throws -> SubscriptionList {
        SubscriptionList(try await storage.subscriptions())
    }

    /// Starts tracking a Subscription the owner entered by hand.
    @discardableResult
    public func add(_ details: SubscriptionDetails) async throws -> Subscription {
        let subscription = Subscription(details: try details.checked())
        try await storage.save(subscription)
        return subscription
    }

    /// Replaces the details of a tracked Subscription.
    public func edit(_ id: Subscription.ID, _ details: SubscriptionDetails) async throws {
        let details = try details.checked()
        let found = try await storage.updateSubscription(id) { $0.details = details }
        guard found else { throw SubscriptionError.notFound }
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
