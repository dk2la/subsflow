import Foundation

extension Subsflow {
    /// What is known about a Receipt that couldn't be read: only its day, from which the next renewal follows once the
    /// owner has filled in the interval.
    public func details(of receipt: UnreadableReceipt) -> FindingDetails {
        FindingDetails(receipt, today: today, timeZone: timeZone())
    }

    /// Confirms a Receipt that the owner filled in as one for a Subscription. It counts as read from then on, so later
    /// Receipts with the same service name are matched to it.
    ///
    /// If that service is already tracked from this Mailbox, it stays as the owner has it, and the Receipt counts like any
    /// other one for it.
    /// - Parameter day: the day of its Charge, if that isn't the day of the email.
    /// - Returns: the id of the tracked item.
    @discardableResult
    public func confirm(
        _ receipt: UnreadableReceipt, as details: SubscriptionDetails, state: SubscriptionState = .active,
        chargedOn day: CalendarDay? = nil
    ) async throws -> UUID {
        let details = try details.checked(today: today)
        let item = ReceiptItem(
            service: details.name, kind: .subscription, price: details.price, renewal: details.renewal.interval,
            isTrial: state == .trial)
        return try await fillIn(receipt, with: item, chargedOn: state == .trial ? nil : day) { finding, filled in
            try await track(finding, as: details, state: state, correcting: filled).id
        } delete: { try await $0.deleteSubscription($1) }
    }

    /// The same for a Usage-based Service.
    /// - Parameters:
    ///   - amount: what the Receipt is for.
    ///   - day: the day of its Charge, if that isn't the day of the email.
    @discardableResult
    public func confirm(
        _ receipt: UnreadableReceipt, as details: UsageBasedServiceDetails, amount: Money,
        chargedOn day: CalendarDay? = nil
    ) async throws -> UUID {
        let details = try details.checked()
        guard amount.amount > 0 else { throw ChargeError.invalid([.amount]) }
        let item = ReceiptItem(service: details.name, kind: .usageBased, price: amount)
        return try await fillIn(receipt, with: item, chargedOn: day) { finding, filled in
            try await track(finding, as: details, correcting: filled, to: amount).id
        } delete: { try await $0.deleteUsageBasedService($1) }
    }

    /// - Parameters:
    ///   - track: starts tracking the Finding, and returns the id of the item.
    ///   - delete: takes that back.
    private func fillIn(
        _ unreadable: UnreadableReceipt, with item: ReceiptItem, chargedOn day: CalendarDay?,
        track: (Finding, Receipt) async throws -> UUID,
        delete: @escaping @Sendable (Subsflow, UUID) async throws -> Void
    ) async throws -> UUID {
        let unreadable = try await waiting(unreadable)
        if let day, day > today { throw ChargeError.invalid([.day]) }
        var receipt = Receipt(
            mailbox: unreadable.mailbox, emailID: unreadable.emailID, date: unreadable.date, item: item, filledIn: true,
            received: unreadable.date)
        if let day, day != receipt.day(in: timeZone()) { receipt = receipt.charged(on: day) }
        let filledIn = ScannedEmail(receipt.email, outcome: .receipts([receipt]))
        let before = ScannedEmail(receipt.email, outcome: .unreadable(unreadable))

        let tracked = try await trackedItem(for: receipt)
        // First, so that if saving stops here, it waits as a Finding with what the owner filled in.
        try await storage.save(filledIn)
        if let tracked {
            // Its Charge follows from the Receipt, so there is nothing else to take back.
            await record(UndoableChange(.filledInReceipt, [tracked])) { try await $0.storage.save(before) }
            return tracked
        }
        let finding = try await finding(receipt.findingID)
        let id = try await track(finding, receipt)
        await record(UndoableChange(.filledInReceipt, [id])) { core in
            // First, because the item may be gone already.
            try await core.storage.save(before)
            try await delete(core, id)
        }
        return id
    }

    /// The item already tracked for the service of a Receipt.
    private func trackedItem(for receipt: Receipt) async throws -> UUID? {
        let isSame = { (source: ItemSource) in source.findingID == receipt.findingID }
        if let id = try await tracked().current.first(where: { $0.sources.contains(where: isSame) })?.id {
            return id
        }
        return try await storage.usageBasedServices().first { $0.sources.contains(where: isSame) }?.id
    }
}
