/// The Charges that Subscriptions had when they were merged.
///
/// A Charge seen from both sides counts once: the same amount at most three days apart, or an expected one near another
/// one. Each counts as the same as at most one on the other side. Whatever differs in amount stays.
struct PastCharges {
    /// The day of the merge, which is still part of it.
    let end: CalendarDay
    private(set) var entries: [Charge.ID: Entry] = [:]
    private(set) var apart = Apart()
    private var findings: [Set<Finding.ID>] = []
    /// Those from before the merge.
    private var members: [(reconciliation: Reconciliation, gives: Kept)] = []
    /// The shortest interval so far.
    private var interval: RenewalInterval?

    init(until end: CalendarDay) { self.end = end }

    /// What the owner kept of one of them.
    struct Kept {
        /// Then the renewals it has dealt with are part of it, even if another device did so after the merge.
        let renewal: Bool
        let interval: Bool
        /// With it come the Notices about that.
        let price: Bool
    }

    /// Adds what one of them had by then.
    mutating func add(_ member: Reconciliation, countingBoth: Bool, giving kept: Kept) {
        members.append((member, kept))
        let interval = member.subscription.details.renewal.interval
        let shortest = [interval, self.interval].compactMap(\.self).min { $0.tolerance < $1.tolerance }!
        var added = member.entries.filter { kept.renewal || $1.charge.status == .confirmed || $1.renewal <= end }
        if !countingBoth {
            for (id, other) in Entry.pairs(entries, added, every: shortest) {
                entries[id] = entries[id]!.combined(with: added[other]!)
                added[other] = nil
            }
        }
        for (id, var entry) in added where entries[id] == nil {
            entry.settle()
            entries[id] = entry
        }
        for id in entries.keys { entries[id]!.settle() }

        apart.sets += member.apart.sets
        findings.append(Set(member.subscription.sources.map(\.findingID)))
        if countingBoth, findings.count > 1 { apart.sets.append(findings) }
        self.interval = shortest
    }
}

extension PastCharges {
    /// What the owner hasn't seen yet about those from before the merge.
    func notices(seen: Set<Notice.ID>) -> [Notice] {
        members.flatMap { member, gives in
            member.notices(seen: seen).filter { if case .priceChange = $0.kind { gives.price } else { true } }
        }
    }

    /// The interval that each Finding showed when it last counted.
    var countedIntervals: [Finding.ID: RenewalInterval] {
        members.reduce(into: [:]) { $0.merge($1.reconciliation.countedIntervals) { $1 } }
    }

    /// What an announcement from before the merge still gives: what it gave the one that the owner kept that detail of. Nil
    /// if it arrived later.
    func plan(for receipt: Evidence, on day: CalendarDay) -> Reconciliation.Plan? {
        guard receipt.localDay <= end else { return nil }
        func gives(_ kept: KeyPath<Kept, Bool>, _ detail: KeyPath<Reconciliation.Plan, Bool>) -> Bool {
            members.contains { member, gives in
                gives[keyPath: kept] && member.plans.contains { $0.receipt.source == receipt.source && $0[keyPath: detail] }
            }
        }
        return Reconciliation.Plan(
            receipt: receipt, day: day, givesDay: gives(\.renewal, \.givesDay), givesPrice: gives(\.price, \.givesPrice),
            givesInterval: gives(\.interval, \.givesInterval))
    }
}

/// Which Findings never show the same Charge.
struct Apart {
    /// Within each element, a Finding of one set is apart from those of the other sets.
    fileprivate(set) var sets: [[Set<Finding.ID>]] = []

    var isEmpty: Bool { sets.isEmpty }

    func callAsFunction(_ a: Finding.ID, _ b: Finding.ID) -> Bool {
        sets.contains { sides in
            guard let a = sides.firstIndex(where: { $0.contains(a) }), let b = sides.firstIndex(where: { $0.contains(b) })
            else { return false }
            return a != b
        }
    }
}

extension Reconciliation {
    /// How many confirmed Charges look the same as one of the other Subscription.
    func sharedCharges(with other: Reconciliation) -> Int {
        let interval = [self, other].map(\.subscription.details.renewal.interval).min { $0.tolerance < $1.tolerance }!
        return Entry.pairs(entries, other.entries, every: interval).count {
            entries[$0]!.charge.status == .confirmed && other.entries[$1]!.charge.status == .confirmed
        }
    }
}

extension Entry {
    /// The Charges that are the same on both sides, the closest ones first.
    fileprivate static func pairs(
        _ left: [Charge.ID: Entry], _ right: [Charge.ID: Entry], every interval: RenewalInterval
    ) -> [(Charge.ID, Charge.ID)] {
        var candidates: [(distance: Int, left: Charge.ID, right: Charge.ID)] = []
        for (id, entry) in left {
            for (other, candidate) in right {
                guard let distance = entry.distance(toSame: candidate, every: interval) else { continue }
                candidates.append((distance, id, other))
            }
        }
        var paired: (left: Set<Charge.ID>, right: Set<Charge.ID>) = ([], [])
        return candidates.sorted(by: <).compactMap { _, id, other in
            guard !paired.left.contains(id), !paired.right.contains(other) else { return nil }
            paired.left.insert(id)
            paired.right.insert(other)
            return (id, other)
        }
    }

    /// How many days apart both are, if they are the same Charge.
    private func distance(toSame other: Entry, every interval: RenewalInterval) -> Int? {
        guard charge.status == .confirmed, other.charge.status == .confirmed else {
            let distance = abs(renewal.days(to: other.renewal))
            return distance <= interval.tolerance ? distance : nil
        }
        return evidence.flatMap { mine in
            other.evidence.filter { !$0.amounts.isDisjoint(with: mine.amounts) }.map { abs($0.day.days(to: mine.day)) }
        }.filter { $0 <= interval.sameChargeLimit }.min()
    }

    /// The one with more to support it, with the Receipts of both.
    fileprivate func combined(with other: Entry) -> Entry {
        var combined = support >= other.support ? self : other
        combined.receipts = (receipts + other.receipts).sorted {
            ($0.day, $0.source.date, $0.source.emailID.value) < ($1.day, $1.source.date, $1.source.emailID.value)
        }
        combined.findings = findings.union(other.findings)
        combined.announcement = combined.announcement ?? announcement ?? other.announcement
        return combined
    }

    private var support: Int {
        charge.status == .expected ? 0 : receipts.contains { $0.price != nil } ? 2 : 1
    }
}
