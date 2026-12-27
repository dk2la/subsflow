/// Where the core keeps tracked Subscriptions.
public protocol SubscriptionStorage: Sendable {
    /// Every Subscription, in any order.
    func subscriptions() async throws -> [Subscription]

    /// Saves a Subscription, replacing any earlier one with the same id.
    func save(_ subscription: Subscription) async throws

    /// Changes a Subscription and adds the Charges that `change` returns, in one step, so that nothing saved in
    /// between is lost. A Charge whose id is already there is left as it is, and one that was deleted returns. False if there is no Subscription
    /// with this id.
    func updateSubscription(
        _ id: Subscription.ID, _ change: @Sendable (inout Subscription) throws -> [Charge]
    ) async throws -> Bool

    /// Does the same, and in the same step first deletes these Charges, except those that have been confirmed.
    func updateSubscription(
        _ id: Subscription.ID, deletingExpected charges: Set<Charge.ID>,
        _ change: @Sendable (inout Subscription) throws -> [Charge]
    ) async throws -> Bool

    /// Deletes a Subscription. If another device changed it at the same time, whatever the owner did last counts.
    /// False if there is none with this id.
    func deleteSubscription(_ id: Subscription.ID) async throws -> Bool
}
