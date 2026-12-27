extension Subsflow {
    /// Records a state the owner chose. Marking a Subscription as Cancelled doesn't cancel anything with the
    /// provider.
    ///
    /// One that had Ended starts again at its first renewal date from today on, with no Charges for the time in
    /// between.
    public func changeState(of id: Subscription.ID, to state: SubscriptionState) async throws {
        try await update(id) { subscription, today in
            subscription.state = state
            while state.renews, subscription.details.renewal.next < today { subscription.details.renewal.advance() }
        }
    }
}
