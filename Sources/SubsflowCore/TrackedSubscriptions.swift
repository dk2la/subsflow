import Foundation

/// Every stored Subscription at one moment, with what is needed to bring it up to date. It knows which ones were merged
/// into another and no longer count.
struct TrackedSubscriptions {
    let today: CalendarDay
    private let timeZone: TimeZone
    private let stored: [Subscription.ID: Subscription]
    let receipts: [Finding.ID: [Receipt]]
    private let saved: [UUID: [Charge]]
    /// Those that count.
    let current: [Subscription]

    init(
        _ subscriptions: [Subscription], receipts: [Finding.ID: [Receipt]], saved: [Charge], today: CalendarDay,
        timeZone: TimeZone
    ) {
        (self.receipts, self.today, self.timeZone) = (receipts, today, timeZone)
        self.saved = Dictionary(grouping: saved, by: \.itemID)
        let stored = Dictionary(subscriptions.map { ($0.id, $0) }) { first, _ in first }
        self.stored = stored

        let replaced = Set(subscriptions.flatMap { $0.merged?.ids ?? [] })
        let candidates = subscriptions.filter { !replaced.contains($0.id) }
        // Two devices may have merged one Subscription with different ones before they synced. Then all of those are the
        // same one, with the details of the latest merge.
        var groups: [(main: Subscription, ids: Set<Subscription.ID>)] = []
        for (main, merged) in candidates.compactMap({ main in main.merged.map { (main, $0) } })
            .sorted(by: { ($0.1.day, $0.0.id.uuidString) > ($1.1.day, $1.0.id.uuidString) })
        {
            let ids = Set(merged.ids + [main.id])
            let touching = groups.filter { !$0.ids.isDisjoint(with: ids) }
            groups.removeAll { !$0.ids.isDisjoint(with: ids) }
            groups.append((touching.first?.main ?? main, touching.reduce(ids) { $0.union($1.ids) }))
        }
        current = candidates.filter { $0.merged == nil } + groups.map { main, ids in
            Self.complete(main, with: ids, from: stored)
        }
    }

    /// Adds what the owner merged with the same Subscriptions on another device.
    private static func complete(
        _ main: Subscription, with ids: some Sequence<Subscription.ID>, from stored: [Subscription.ID: Subscription]
    ) -> Subscription {
        guard let merged = main.merged else { return main }
        var main = main
        main.merged!.ids = MergedSubscriptions(Set(merged.ids).union(ids).subtracting([main.id]), on: merged.day).ids
        main.sources = (main.sources + main.merged!.ids.flatMap { stored[$0]?.sources ?? [] }).withoutRepeats
        return main
    }

    /// The same for one that was just read again.
    func complete(_ subscription: Subscription) -> Subscription {
        Self.complete(subscription, with: current(subscription.id)?.merged?.ids ?? [], from: stored)
    }

    /// The Charges saved for some items, by id.
    func savedCharges(of items: [UUID]) -> [Charge.ID: Charge] {
        Dictionary(items.flatMap { saved[$0] ?? [] }.map { ($0.id, $0) }) { first, _ in first }
    }

    /// The Subscription with this id, or the one it was merged into.
    func current(_ id: Subscription.ID) -> Subscription? {
        current.first { $0.id == id } ?? current.first { $0.merged?.ids.contains(id) == true }
    }

    /// A Subscription as it stands today.
    func reconcile(_ subscription: Subscription) -> Reconciliation { reconcile(subscription, on: today) }

    /// What was taken before a merge is worked out for each Subscription as it was then, with its own renewals. Only
    /// what came later is for the merged one.
    private func reconcile(_ subscription: Subscription, on day: CalendarDay) -> Reconciliation {
        var past: PastCharges?
        if let merged = subscription.merged {
            let mergeDay = min(merged.day, day)
            past = PastCharges(until: mergeDay)
            for member in members(of: merged) {
                past!.add(reconcile(member, on: mergeDay), countingBoth: merged.countsBoth)
            }
        }
        return Reconciliation(
            subscription, receipts: subscription.sources.receipts(in: receipts), saved: saved[subscription.id] ?? [],
            past: past, today: day, timeZone: timeZone)
    }

    /// Those merged directly. What they had replaced themselves is part of them.
    private func members(of merged: MergedSubscriptions) -> [Subscription] {
        let all = merged.ids.compactMap { stored[$0] }
        return all.filter { member in !all.contains { $0.merged?.ids.contains(member.id) == true } }
    }
}
