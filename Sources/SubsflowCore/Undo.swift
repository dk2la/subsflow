import Foundation

/// Something the owner did that can still be undone.
public struct UndoableChange: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case added
        case edited
        case changedState
        case addedCharge
        case confirmedCharge
        case changedReminder
        case confirmedFinding
        case sawNotice
        case filledInReceipt
        case merged
        /// A Finding or an unreadable Receipt. Its `items` are empty, because nothing tracked changed.
        case dismissed
    }

    public var kind: Kind
    /// What was changed.
    public var items: [UUID]

    public init(_ kind: Kind, _ items: [UUID]) {
        self.kind = kind
        self.items = items
    }
}

/// What the owner did with this core, latest last. It isn't stored.
actor UndoHistory {
    struct Step: Sendable {
        let change: UndoableChange
        let undo: @Sendable (Subsflow) async throws -> Void
    }

    private var steps: [Step] = []

    var last: UndoableChange? { steps.last?.change }

    func append(_ step: Step) {
        steps.append(step)
        if steps.count > 100 { steps.removeFirst() }
    }

    /// Taken out before it is undone, so that two quick calls undo two steps and not the same one twice.
    func takeLast() -> Step? { steps.popLast() }
}

extension Subsflow {
    /// What `undo()` would take back. Only what the owner did counts, not what a Scan or a passing renewal did.
    public var undoable: UndoableChange? {
        get async { await history.last }
    }

    /// Takes back the latest thing the owner did. Nil if there is nothing left to undo.
    @discardableResult
    public func undo() async throws -> UndoableChange? {
        guard let step = await history.takeLast() else { return nil }
        do {
            try await step.undo(self)
        } catch {
            // What is gone stays gone, so trying again would only block the earlier steps.
            let isGone =
                error as? SubscriptionError == .notFound || error as? ChargeError == .notFound
                || error as? UsageBasedServiceError == .notFound
            if !isGone { await history.append(step) }
            throw error
        }
        return step.change
    }

    /// Makes something the owner did undoable. `undo` runs once the later steps have been undone.
    func record(_ change: UndoableChange, undo: @escaping @Sendable (Subsflow) async throws -> Void) async {
        await history.append(UndoHistory.Step(change: change, undo: undo))
    }

    func deleteSubscription(_ id: Subscription.ID) async throws {
        guard try await storage.deleteSubscription(id) else { throw SubscriptionError.notFound }
        try await deleteCharges(of: id)
    }

    func deleteUsageBasedService(_ id: UsageBasedService.ID) async throws {
        guard try await storage.deleteUsageBasedService(id) else { throw UsageBasedServiceError.notFound }
        try await deleteCharges(of: id)
    }

    private func deleteCharges(of itemID: UUID) async throws {
        try await storage.deleteCharges(Set(storage.charges().filter { $0.itemID == itemID }.map(\.id)))
    }
}

/// What the owner's change did to one Subscription, as it is stored.
struct SubscriptionChange: Sendable {
    let before: Subscription
    let after: Subscription
}

extension Subsflow {
    /// Makes changes to Subscriptions undoable, as one step.
    func record(_ kind: UndoableChange.Kind, _ changes: [SubscriptionChange]) async {
        let changes = changes.filter { $0.before != $0.after }
        guard !changes.isEmpty else { return }
        await record(UndoableChange(kind, changes.map(\.before.id))) { core in
            try await core.forEachFound(changes) { change in
                let found = try await core.storage.updateSubscription(change.before.id) {
                    $0.takeBack(change)
                    return []
                }
                guard found else { throw SubscriptionError.notFound }
            }
        }
    }

    /// Skips those that no longer exist. Throws `notFound` only if none of them does.
    func forEachFound<Item>(_ items: [Item], _ action: (Item) async throws -> Void) async throws {
        var missing = 0
        for item in items {
            do { try await action(item) } catch SubscriptionError.notFound { missing += 1 }
        }
        if missing > 0, missing == items.count { throw SubscriptionError.notFound }
    }
}

extension Subscription {
    /// Takes back what one change did, and nothing that was changed since, such as on another device. Renewals that have
    /// passed and Receipts that were found since are then accounted for as if the change had never been made, because they
    /// are worked out from what is stored.
    fileprivate mutating func takeBack(_ change: SubscriptionChange) {
        let (before, after) = (change.before, change.after)
        restore(\.details.name, before, after)
        restore(\.details.category, before, after)
        restore(\.details.cancellationLink, before, after)
        restore(\.reminders.isOff, before, after)
        restore(\.reminders.trialDays, before, after)
        restore(\.reminders.renewalDays, before, after)
        changes.removeAll { after.changes.contains($0) && !before.changes.contains($0) }
        changes += before.changes.filter { !after.changes.contains($0) && !changes.contains($0) }
        changes.sort { $0.order < $1.order }
    }

    private mutating func restore<Value: Equatable>(
        _ field: WritableKeyPath<Subscription, Value>, _ before: Subscription, _ after: Subscription
    ) {
        if before[keyPath: field] != after[keyPath: field], self[keyPath: field] == after[keyPath: field] {
            self[keyPath: field] = before[keyPath: field]
        }
    }
}
