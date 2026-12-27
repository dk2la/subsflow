import Foundation

extension Subsflow {
    /// The day it is for the owner now.
    public var today: CalendarDay { CalendarDay(now(), in: timeZone()) }

    /// Every tracked Subscription as it stands today, ready to be sorted, filtered and searched.
    public func subscriptions() async throws -> SubscriptionList {
        SubscriptionList(try await caughtUp().subscriptions)
    }

    /// Starts tracking a Subscription the owner entered by hand.
    @discardableResult
    public func add(_ details: SubscriptionDetails, state: SubscriptionState = .active) async throws -> Subscription {
        let subscription = Subscription(details: try details.checked(today: today), state: state)
        try await storage.save(subscription)
        return subscription
    }

    /// Replaces the details of a tracked Subscription.
    public func edit(_ id: Subscription.ID, _ details: SubscriptionDetails) async throws {
        try await update(id) { subscription, today in
            subscription.details = try details.checked(today: today, replacing: subscription.details)
        }
    }
}

extension Subsflow {
    /// Every Subscription as it stands today, and an expected Charge for each renewal date that passed since it was
    /// last saved. None of it is saved: only something the owner did is, together with what had passed by then.
    /// Otherwise a device that was offline could replace a newer edit made on another one.
    func caughtUp() async throws -> (subscriptions: [Subscription], charges: [Charge]) {
        let today = today
        var charges: [Charge] = []
        let subscriptions = try await storage.subscriptions().map { subscription in
            var subscription = subscription
            charges += subscription.catchUp(to: today)
            return subscription
        }
        return (subscriptions, charges)
    }

    /// Changes a Subscription as it stands today, which `change` is also given.
    func update(
        _ id: Subscription.ID, _ change: @Sendable (inout Subscription, CalendarDay) throws -> Void
    ) async throws {
        let today = today
        let found = try await storage.updateSubscription(id) {
            let charges = $0.catchUp(to: today)
            try change(&$0, today)
            return charges
        }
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
