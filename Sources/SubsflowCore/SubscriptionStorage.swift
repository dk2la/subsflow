/// Where the core keeps tracked Subscriptions.
public protocol SubscriptionStorage: Sendable {
    /// Every Subscription, in any order.
    func subscriptions() async throws -> [Subscription]

    /// Saves a Subscription, replacing any earlier one with the same id.
    func save(_ subscription: Subscription) async throws

    /// Changes a Subscription in one step, so that nothing saved in between is lost. False if there is none
    /// with this id.
    func updateSubscription(
        _ id: Subscription.ID, _ change: @Sendable (inout Subscription) -> Void
    ) async throws -> Bool
}
