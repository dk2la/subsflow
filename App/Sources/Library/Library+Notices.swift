import SubsflowCore

extension Library {
    /// What the owner should still see about a Subscription, newest first.
    func notices(of id: Subscription.ID) -> [Notice] { notices.filter { $0.subscriptionID == id } }

    func markSeen(_ ids: [Notice.ID]) async throws {
        do {
            try await core.markSeen(ids)
        } catch {
            await reload()  // Some of them may be marked.
            throw error
        }
        await reload()
    }
}
