import Foundation

/// What a Subscription replaces, if the owner made it by merging others.
///
/// The ones it replaces stay stored as they were, but no longer count. So a merge is a single record, which arrives
/// whole on the owner's other devices, and taking it back brings back both exactly.
public struct MergedSubscriptions: Hashable, Sendable {
    /// Everything it replaces, including what those had replaced themselves. In the same order on every device.
    public var ids: [Subscription.ID]
    /// The day the owner merged them. What was taken until then is worked out for each one separately.
    public var day: CalendarDay
    /// Whether a Charge of the same amount on each side is two Charges. Otherwise they are one, seen twice.
    public var countsBoth: Bool
    public var kept: Kept

    /// Which of them the details that Receipts can change were kept from. Until the owner changes such a detail, it is
    /// worked out from that one, so that a Receipt from before the merge still counts when it is found later.
    public struct Kept: Hashable, Sendable, Codable {
        public var price: Subscription.ID?
        public var interval: Subscription.ID?
        public var nextRenewal: Subscription.ID?
        public var state: Subscription.ID?

        public init() {}
    }

    public init(
        _ ids: some Sequence<Subscription.ID>, on day: CalendarDay, countsBoth: Bool = false, kept: Kept = Kept()
    ) {
        self.ids = Set(ids).sorted { $0.uuidString < $1.uuidString }
        (self.day, self.countsBoth, self.kept) = (day, countsBoth, kept)
    }

    /// What the owner changed is no longer worked out from the ones it was merged from.
    mutating func changed(price: Bool, renewalAndState: Bool) {
        if price { kept.price = nil }
        if renewalAndState { (kept.interval, kept.nextRenewal, kept.state) = (nil, nil, nil) }
    }
}

/// Two Subscriptions that the owner is about to merge, and which details to keep. It starts with sensible ones, and
/// doesn't take a choice that can't be saved.
public struct SubscriptionMerge: Hashable, Sendable {
    public enum Side: Hashable, Sendable, CaseIterable {
        case first, second
    }

    public enum Detail: Hashable, Sendable, CaseIterable {
        case name, price, interval, state, nextRenewal, category, reminders, cancellationLink
    }

    /// Both as they stood when the owner started.
    public let first: Subscription
    public let second: Subscription
    /// How many confirmed Charges look the same on both sides.
    public let sharedCharges: Int
    /// Whether to count each of those twice, because both were really taken. This also goes for later ones.
    public var countsBoth = false
    private let today: CalendarDay
    private var chosen: [Detail: Side]
    /// What the owner chose, as opposed to what was suggested.
    private var isOwn: Set<Detail> = []

    /// - Parameter latest: the side whose details are more recent, if that is known.
    init(_ first: Subscription, _ second: Subscription, latest: Side?, sharedCharges: Int, today: CalendarDay) {
        (self.first, self.second, self.sharedCharges, self.today) = (first, second, sharedCharges, today)
        func better(_ rank: (Subscription) -> Int, or side: Side) -> Side {
            rank(first) == rank(second) ? side : rank(first) > rank(second) ? .first : .second
        }
        // The one still in use, or else the one charged last.
        let main = better({ $0.state.rank }, or: latest ?? .first)
        chosen = Dictionary(uniqueKeysWithValues: Detail.allCases.map { ($0, main) })
        // What the owner set up on only one of them isn't lost.
        chosen[.reminders] = better({ $0.reminders == ReminderChoices() ? 0 : 1 }, or: main)
        chosen[.cancellationLink] = better({ $0.details.linkRank }, or: main)
    }

    public subscript(side: Side) -> Subscription { side == .first ? first : second }

    /// The side a detail is kept from. Setting one that isn't offered changes nothing.
    public subscript(detail: Detail) -> Side {
        get { chosen[detail]! }
        set {
            guard offers(newValue, for: detail) else { return }
            chosen[detail] = newValue
            isOwn.insert(detail)
            if !offers(self[.nextRenewal], for: .nextRenewal) { chosen[.nextRenewal] = self[.state] }
        }
    }

    /// Whether a detail can be kept from this side. Only one that has Ended can have a date in the past.
    public func offers(_ side: Side, for detail: Detail) -> Bool {
        detail != .nextRenewal || self[self[.state]].state == .ended || self[side].details.renewal.next >= today
    }

    /// Whether there is anything to choose.
    public func differs(in detail: Detail) -> Bool {
        let (a, b) = (first.details, second.details)
        return switch detail {
        case .name: a.name != b.name
        case .price: a.price != b.price
        case .interval: a.renewal.interval != b.renewal.interval
        case .state: first.state != second.state
        case .nextRenewal: a.renewal.next != b.renewal.next
        case .category: a.category != b.category
        case .reminders: first.reminders != second.reminders
        case .cancellationLink: a.cancellationPage != b.cancellationPage
        }
    }

    /// Makes the same choices for the same two as they are now.
    func applied(to other: SubscriptionMerge) -> SubscriptionMerge {
        var other = other
        other.countsBoth = countsBoth
        // The state decides which dates are offered.
        for detail in [.state] + isOwn.subtracting([.state]) where isOwn.contains(detail) { other[detail] = self[detail] }
        return other
    }

    /// Whether the owner saw both as they are now.
    func isCurrent(_ now: SubscriptionMerge) -> Bool {
        (first, second, sharedCharges) == (now.first, now.second, now.sharedCharges)
    }

    var details: SubscriptionDetails {
        func kept(_ detail: Detail) -> SubscriptionDetails { self[self[detail]].details }
        let name = kept(.name).name
        let next = kept(.nextRenewal).renewal
        // The known link depends on the name, which may come from the other one.
        let page = kept(.cancellationLink).cancellationPage?.text ?? ""
        return SubscriptionDetails(
            name: name, price: kept(.price).price,
            renewal: RenewalSchedule(
                every: kept(.interval).renewal.interval, next: next.next, dayOfMonth: next.dayOfMonth),
            category: kept(.category).category,
            cancellationLink: CancellationLink(typed: page, for: name) ?? kept(.cancellationLink).cancellationLink)
    }
}

extension SubscriptionState {
    fileprivate var rank: Int {
        switch self {
        case .active: 3
        case .trial: 2
        case .cancelled: 1
        case .ended: 0
        }
    }
}

extension SubscriptionDetails {
    fileprivate var linkRank: Int {
        switch cancellationLink {
        case .own, .removed: 2
        case .known: cancellationPage == nil ? 0 : 1
        }
    }
}

extension Subsflow {
    /// What to suggest when the owner merges two Subscriptions.
    public func merge(of first: Subscription.ID, _ second: Subscription.ID) async throws -> SubscriptionMerge {
        let tracked = try await tracked()
        guard let a = tracked.current(first), let b = tracked.current(second), a.id != b.id else {
            throw SubscriptionError.notFound
        }
        let (left, right) = (tracked.reconcile(a), tracked.reconcile(b))
        let days = [left, right].map { $0.charges.filter { $0.status == .confirmed }.map(\.day).max() }
        let latest: SubscriptionMerge.Side? =
            days[0] == days[1] ? nil : days[1].map { $0 > days[0] ?? $0.adding(days: -1) } ?? false ? .second : .first
        return SubscriptionMerge(
            left.subscription, right.subscription, latest: latest, sharedCharges: left.sharedCharges(with: right),
            today: tracked.today)
    }

    /// The same choices, with both Subscriptions as they are now.
    public func updated(_ merge: SubscriptionMerge) async throws -> SubscriptionMerge {
        merge.applied(to: try await self.merge(of: merge.first.id, merge.second.id))
    }

    /// Makes one Subscription of two, with the details the owner chose, the Charges of both, and the Receipts of both
    /// from now on. Throws `changed` if either one isn't as the owner saw it any more: show them `updated` first.
    @discardableResult
    public func merge(_ merge: SubscriptionMerge) async throws -> Subscription {
        // Such as by a Scan. What the owner chose from may not be true any more.
        guard merge.isCurrent(try await self.merge(of: merge.first.id, merge.second.id)) else {
            throw SubscriptionMergeError.changed
        }
        let (a, b) = (merge.first, merge.second)
        let ids = MergedSubscriptions([a.id, b.id], on: today).ids
        var kept = MergedSubscriptions.Kept()
        kept.price = merge[merge[.price]].id
        kept.interval = merge[merge[.interval]].id
        kept.nextRenewal = merge[merge[.nextRenewal]].id
        kept.state = merge[merge[.state]].id
        let details = merge.details
        // The same two merged on two devices make one, because the id follows from theirs.
        var merged = Subscription(
            id: UUID(hashOf: "merge|" + ids.map(\.uuidString).joined(separator: "|")),
            details: try details.checked(today: today, replacing: details), state: merge[merge[.state]].state,
            reminders: merge[merge[.reminders]].reminders, decisions: OwnerDecisions(on: decisionDay))
        merged.sources = (a.sources + b.sources).withoutRepeats
        merged.merged = MergedSubscriptions(
            ids + (a.merged?.ids ?? []) + (b.merged?.ids ?? []), on: today, countsBoth: merge.countsBoth,
            kept: kept)
        try await storage.save(merged)
        await record(UndoableChange(.merged, [merged.id])) { [id = merged.id] in try await $0.deleteSubscription(id) }
        return merged
    }
}

extension [ItemSource] {
    /// The first one of each Finding.
    var withoutRepeats: [ItemSource] {
        var seen = Set<Finding.ID>()
        return filter { seen.insert($0.findingID).inserted }
    }
}

public enum SubscriptionMergeError: Error, Equatable {
    /// Something new was found or changed while the owner was choosing.
    case changed
}

extension SubscriptionMergeError: LocalizedError {
    public var errorDescription: String? {
        "Something changed in the meantime. Check the details, then merge again."
    }
}
