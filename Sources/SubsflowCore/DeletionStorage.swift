/// How the core removes what it keeps.
///
/// Storage that syncs has to keep a deleted record and mark it, because a record that is simply gone would come
/// back from another device. Apart from saving it again, which brings it back, a marked record behaves as if it
/// weren't there.
public protocol DeletionStorage: Sendable {
    /// Deletes a Subscription and all its Charges in one step. False if there is none with this id.
    func deleteSubscription(_ id: Subscription.ID) async throws -> Bool

    /// Does what `updateSubscription(_:_:)` does, and in the same step first deletes these Charges, except those that
    /// have been confirmed. One of them that `change` returns is added again.
    func updateSubscription(
        _ id: Subscription.ID, deleting charges: Set<Charge.ID>,
        _ change: @Sendable (inout Subscription) throws -> [Charge]
    ) async throws -> Bool
}
