import SubsflowCore

extension Library {
    /// What to suggest when the owner merges two Subscriptions.
    func merge(of first: Subscription.ID, _ second: Subscription.ID) async throws -> SubscriptionMerge {
        try await core.merge(of: first, second)
    }

    /// The same choices, with both Subscriptions as they are now.
    func updated(_ merge: SubscriptionMerge) async throws -> SubscriptionMerge { try await core.updated(merge) }

    func merge(_ merge: SubscriptionMerge) async throws -> Subscription.ID {
        let id = try await core.merge(merge).id
        await reload()
        return id
    }
}
