import SubsflowCore

// Dismissing what waits for review, and filling in what couldn't be read.
extension Scans {
    /// Returns what `undo` needs to bring it back.
    @discardableResult
    func dismiss(_ finding: Finding) async throws -> Dismissal {
        let dismissal = try await core.dismiss(finding)
        await changed()
        return dismissal
    }

    @discardableResult
    func dismiss(_ receipt: UnreadableReceipt) async throws -> Dismissal {
        let dismissal = try await core.dismiss(receipt)
        await changed()
        return dismissal
    }

    func undo(_ dismissal: Dismissal) async throws {
        try await core.undo(dismissal)
        await changed()
    }

    func details(of receipt: UnreadableReceipt) -> FindingDetails { core.details(of: receipt) }

    func confirm(
        _ receipt: UnreadableReceipt, as details: SubscriptionDetails, state: SubscriptionState
    ) async throws {
        try await core.confirm(receipt, as: details, state: state)
        await changed()
    }

    func confirm(_ receipt: UnreadableReceipt, as details: UsageBasedServiceDetails, amount: Money) async throws {
        try await core.confirm(receipt, as: details, amount: amount)
        await changed()
    }
}
