extension Subsflow {
    /// Records a state the owner chose. Marking a Subscription as Cancelled doesn't cancel anything with the
    /// provider.
    ///
    /// One that had Ended starts again at its first renewal date from today on, with no Charges for the time in
    /// between.
    public func changeState(of id: Subscription.ID, to state: SubscriptionState) async throws {
        try await changeState(of: [id], to: state)
    }

    /// Does the same for several, as one step to undo. Those that can't change to this state stay as they are.
    public func changeState(of ids: [Subscription.ID], to state: SubscriptionState) async throws {
        var changes: [SubscriptionChange] = []
        do {
            try await forEachFound(ids) { id in
                changes.append(
                    try await update(id) { subscription, today in
                        guard subscription.state.changes.contains(state) else { return }
                        subscription.state = state
                        while state.renews, subscription.details.renewal.next < today {
                            subscription.details.renewal.advance()
                        }
                    })
            }
        } catch {
            await record(.changedState, changes)
            throw error
        }
        await record(.changedState, changes)
    }
}
