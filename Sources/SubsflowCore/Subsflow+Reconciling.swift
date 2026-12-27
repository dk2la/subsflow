import Foundation
import Synchronization

extension Subsflow {
    /// Everything tracked as it stands today. None of it is saved: only something the owner did is, together with what
    /// had passed by then. Otherwise a device that was offline could replace a newer edit made on another one.
    func reconciled() async throws -> (subscriptions: [Reconciliation], charges: [Charge]) {
        let tracked = try await tracked()
        let services = try await storage.usageBasedServices()
        let reconciled = tracked.current.map(tracked.reconcile)
        var charges = tracked.savedCharges(of: services.map(\.id))
        for charge in reconciled.flatMap(\.charges) { charges[charge.id] = charge }
        for service in services {
            let receipts = service.sources.receipts(in: tracked.receipts)
            for charge in usageCharges(of: service.id, receipts) { charges[charge.id] = charge }
        }
        return (reconciled, Array(charges.values))
    }

    /// Everything about Subscriptions that is stored.
    func tracked() async throws -> TrackedSubscriptions {
        // Charges come last, so that a renewal saved in between is in at least one of the two.
        let subscriptions = try await storage.subscriptions()
        let receipts = try await receiptsByFinding()
        return TrackedSubscriptions(
            subscriptions, receipts: receipts, saved: try await storage.charges(), today: today, timeZone: timeZone())
    }

    /// The Receipts read so far, without dismissed ones, by the id of the Finding they belong to, newest first.
    func receiptsByFinding() async throws -> [Finding.ID: [Receipt]] {
        let receipts = try await undismissedEmails().flatMap { email -> [Receipt] in
            guard case .receipts(let receipts) = email.outcome else { return [] }
            return receipts
        }
        return Dictionary(grouping: receipts, by: \.findingID)
            .mapValues { $0.sorted { ($0.date, $0.emailID.value) > ($1.date, $1.emailID.value) } }
    }

    /// Changes a Subscription as it stands today, which `change` is also given. Only what `change` changed is saved, so that
    /// Receipts found later still count for the rest. Pass the result to `record` if the owner made the change, so that it
    /// can be undone.
    @discardableResult
    func update(
        _ id: Subscription.ID, _ change: @Sendable (inout Subscription, CalendarDay) throws -> Void
    ) async throws -> SubscriptionChange {
        let (time, decisionDay, tracked) = (now(), decisionDay, try await tracked())
        let today = tracked.today
        // It may have been merged into another one since the owner chose it.
        guard let id = tracked.current(id)?.id else { throw SubscriptionError.notFound }
        let result = Mutex<SubscriptionChange?>(nil)
        let found = try await storage.updateSubscription(id) { stored in
            let before = stored
            let current = tracked.reconcile(tracked.complete(stored)).subscription
            var changed = current
            try change(&changed, today)
            stored.reminders = changed.reminders
            stored.details.name = changed.details.name
            stored.details.category = changed.details.category
            stored.details.cancellationLink = changed.details.cancellationLink

            var passed: [Charge] = []
            if let decision = OwnerChange(from: current, to: changed, time: time, day: today, until: decisionDay) {
                passed = tracked.reconcile(tracked.complete(stored)).passedRenewals
                stored.changes.append(decision)
                // Going back and forth on one day decides nothing.
                let undecided = stored.withoutStateChanges(on: today)
                if decision.state != nil, tracked.isSame(stored, undecided) { stored = undecided }
            }
            result.withLock { [stored] in $0 = SubscriptionChange(before: before, after: stored) }
            return passed
        }
        guard found, let change = result.withLock({ $0 }) else { throw SubscriptionError.notFound }
        return change
    }

    /// The Charges that Receipts show for a Usage-based Service: one for each amount that was taken. A Trial has
    /// none, because its price is what it will cost later, and neither has an announcement.
    private func usageCharges(of id: UsageBasedService.ID, _ receipts: [CorrectedReceipt]) -> [Charge] {
        var lines: [GmailMessageID: Int] = [:]
        return receipts.compactMap { corrected in
            let receipt = corrected.receipt
            let line = lines[receipt.emailID, default: 0]
            lines[receipt.emailID] = line + 1
            let day = CalendarDay(receipt.date, in: timeZone())
            guard !receipt.isAnnouncement, let price = corrected.price, price.amount > 0, !corrected.isTrial, day <= today else { return nil }
            return Charge(
                id: Charge.usageID(of: id, in: receipt.emailID, line: line), itemID: id, day: day, amount: price,
                status: .confirmed)
        }
    }
}
