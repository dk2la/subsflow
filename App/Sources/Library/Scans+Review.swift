import SubsflowCore

// Dismissing what waits for review, and filling in what couldn't be read.
extension Scans {
    func dismiss(_ finding: Finding) async throws {
        try await core.dismiss(finding)
        await changed()
    }

    func dismiss(_ receipt: UnreadableReceipt) async throws {
        try await core.dismiss(receipt)
        await changed()
    }

    func details(of receipt: UnreadableReceipt) -> FindingDetails { core.details(of: receipt) }

    func confirm(
        _ receipt: UnreadableReceipt, as details: SubscriptionDetails, state: SubscriptionState,
        chargedOn day: CalendarDay?
    ) async throws {
        try await core.confirm(receipt, as: details, state: state, chargedOn: day)
        await changed()
    }

    func confirm(
        _ receipt: UnreadableReceipt, as details: UsageBasedServiceDetails, amount: Money, chargedOn day: CalendarDay?
    ) async throws {
        try await core.confirm(receipt, as: details, amount: amount, chargedOn: day)
        await changed()
    }
}
