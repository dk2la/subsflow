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

    /// Changes the details of a tracked Subscription.
    /// - Parameter original: the details the owner started from. What they left as it was isn't changed, even if it is
    ///   something else by now, such as a price that a Scan has found meanwhile.
    public func edit(
        _ id: Subscription.ID, _ details: SubscriptionDetails, from original: SubscriptionDetails? = nil
    ) async throws {
        let change = try await update(id) { subscription, today in
            let current = subscription.details
            subscription.details = try current.changed(from: original ?? current, to: details)
                .checked(today: today, replacing: current)
        }
        await record(.edited, [change])
    }
}

extension SubscriptionDetails {
    /// These details with only what differs between two others.
    fileprivate func changed(from old: SubscriptionDetails, to new: SubscriptionDetails) -> SubscriptionDetails {
        var details = self
        if new.name != old.name { details.name = new.name }
        if new.price != old.price { details.price = new.price }
        if new.category != old.category { details.category = new.category }
        if new.cancellationLink != old.cancellationLink { details.cancellationLink = new.cancellationLink }
        var renewal = new.renewal
        renewal.interval = old.renewal.interval
        // The day of the month belongs to the date.
        if renewal != old.renewal { details.renewal = new.renewal }
        details.renewal.interval =
            new.renewal.interval == old.renewal.interval ? self.renewal.interval : new.renewal.interval
        return details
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
