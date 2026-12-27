import SubsflowCore

extension Library {
    /// What the owner should still see about a Subscription, newest first.
    func notices(of id: Subscription.ID) -> [Notice] { notices.filter { $0.subscriptionID == id } }

    func markSeen(_ id: Notice.ID) async throws {
        try await core.markSeen(id)
        await reload()
    }
}
