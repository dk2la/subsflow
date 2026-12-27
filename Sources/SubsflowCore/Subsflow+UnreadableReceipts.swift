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
    /// If that service is already tracked from this Mailbox, the Receipt only adds its Charge there.
    /// - Returns: the id of the tracked item.
    @discardableResult
    public func confirm(
        _ receipt: UnreadableReceipt, as details: SubscriptionDetails, state: SubscriptionState = .active
    ) async throws -> UUID {
        let details = try details.checked(today: today)
        let item = ReceiptItem(
            service: details.name, kind: .subscription, price: details.price, renewal: details.renewal.interval,
            isTrial: state == .trial)
        return try await fillIn(receipt, with: item) { finding, filled in
            try await track(finding, as: details, state: state, correcting: filled).id
        } delete: { try await $0.deleteSubscription($1) }
    }

    /// The same for a Usage-based Service.
    /// - Parameter amount: what the Receipt is for.
    @discardableResult
    public func confirm(
        _ receipt: UnreadableReceipt, as details: UsageBasedServiceDetails, amount: Money
    ) async throws -> UUID {
        let details = try details.checked()
        guard amount.amount > 0 else { throw ChargeError.invalid([.amount]) }
        let item = ReceiptItem(service: details.name, kind: .usageBased, price: amount)
        return try await fillIn(receipt, with: item) { finding, filled in
            try await track(finding, as: details, correcting: filled, to: amount).id
        } delete: { try await $0.deleteUsageBasedService($1) }
    }

    /// - Parameters:
    ///   - track: starts tracking the Finding, and returns the id of the item.
    ///   - delete: takes that back.
    private func fillIn(
        _ unreadable: UnreadableReceipt, with item: ReceiptItem, track: (Finding, Receipt) async throws -> UUID,
        delete: @escaping @Sendable (Subsflow, UUID) async throws -> Void
    ) async throws -> UUID {
        try await checkIsWaiting(unreadable)
        let receipt = Receipt(
            mailbox: unreadable.mailbox, emailID: unreadable.emailID, date: unreadable.date, item: item)
        let filledIn = ScannedEmail(
            mailbox: receipt.mailbox, emailID: receipt.emailID, outcome: .receipts([receipt]))
        let before = ScannedEmail(
            mailbox: receipt.mailbox, emailID: receipt.emailID, outcome: .unreadable(unreadable))

        if let (id, chargeID) = try await trackedItem(for: receipt) {
            let day = CalendarDay(receipt.date, in: timeZone())
            let earlier = try await storage.charges().first { $0.id == chargeID }
            if let price = item.price, !item.isTrial, day <= today {
                try await storage.save(
                    Charge(id: chargeID, itemID: id, day: day, amount: price, status: .confirmed))
            }
            try await storage.save(filledIn)
            await record(UndoableChange(.filledInReceipt, [id])) { core in
                if let earlier {
                    try await core.storage.save(earlier)
                } else {
                    try await core.storage.deleteCharges([chargeID])
                }
                try await core.storage.save(before)
            }
            return id
        }
        // First, so that if saving stops here, it waits as a Finding with what the owner filled in.
        try await storage.save(filledIn)
        var finding = try await findings().first { $0.id == receipt.findingID }
            ?? Finding(id: receipt.findingID, receipts: [])
        // Missing if it is older than one the owner dismissed, and so older than all the others too.
        if !finding.receipts.contains(receipt) { finding.receipts.append(receipt) }
        let id = try await track(finding, receipt)
        await record(UndoableChange(.filledInReceipt, [id])) { core in
            // First, because the item may be gone already.
            try await core.storage.save(before)
            try await delete(core, id)
        }
        return id
    }

    /// The item already tracked for the service of a Receipt, and the id of the Receipt's Charge there.
    private func trackedItem(for receipt: Receipt) async throws -> (id: UUID, charge: Charge.ID)? {
        let isSame = { (source: ItemSource?) in source?.findingID == receipt.findingID }
        if let id = try await storage.subscriptions().first(where: { isSame($0.source) })?.id {
            return (id, Charge.renewalID(of: id, on: CalendarDay(receipt.date, in: timeZone())))
        }
        if let id = try await storage.usageBasedServices().first(where: { isSame($0.source) })?.id {
            return (id, Charge.usageID(of: id, in: receipt.emailID))
        }
        return nil
    }
}
