import Foundation

/// A Subscription as it stands on a day: what the owner decided, brought up to date with its Receipts and the renewal
/// dates that passed.
///
/// It is worked out from what is stored whenever it is needed, and it depends on nothing else. So it makes no
/// difference when or in which order Receipts were found, or on which device. Nothing of it is saved by itself, so it
/// never replaces something the owner did.
struct Reconciliation {
    /// The Subscription as it was stored.
    private let stored: Subscription
    /// What was taken before it was merged, if it was.
    private let past: PastCharges?
    private(set) var subscription: Subscription
    private(set) var entries: [Charge.ID: Entry] = [:]
    /// The Receipts that changed the price or interval, oldest first.
    private var changes: [(from: Notice.Terms, to: Notice.Terms, entry: Entry)] = []

    /// Its Charges, with an expected one for each renewal that passed without evidence.
    var charges: [Charge] {
        entries.values.map(\.charge).map {
            Charge(id: $0.id, itemID: stored.id, day: $0.day, amount: $0.amount, status: $0.status)
        }
    }

    /// Findings whose Receipts are never for the same Charge, because the owner said so when merging.
    var apart: Apart { past?.apart ?? Apart() }

    /// A Charge to save for each renewal date it has dealt with, because the schedule goes on from there. They are saved
    /// as expected: what a Receipt shows is always worked out from the Receipt.
    var passedRenewals: [Charge] {
        entries.values.filter { $0.isRenewal && !$0.isSaved }.map {
            Charge(
                id: $0.charge.id, itemID: stored.id, day: $0.renewal, amount: $0.charge.amount, status: .expected)
        }
    }

    /// - Parameters:
    ///   - receipts: all Receipts from its sources, in any order.
    ///   - saved: its Charges in storage.
    ///   - past: the Charges of those it was merged from. The Receipts until then are part of it.
    init(
        _ stored: Subscription, receipts: [CorrectedReceipt], saved: [Charge], past: PastCharges? = nil,
        today: CalendarDay, timeZone: TimeZone
    ) {
        (self.stored, self.past, subscription) = (stored, past, stored)
        entries = past?.entries ?? [:]
        let findings = Set(stored.sources.map(\.findingID))
        for charge in saved { entries[charge.id] = Entry(charge: charge, findings: findings) }
        for evidence in Evidence.sorted(receipts, today: today, timeZone: timeZone) {
            if let past, evidence.localDay <= past.end { continue }
            apply(evidence, today: today)
        }
        passRenewals(today: today)
        applyPrices()
    }

    // MARK: Renewals

    private var tolerance: Int { subscription.details.renewal.interval.tolerance }

    private mutating func apply(_ receipt: Evidence, today: CalendarDay) {
        // Renewals that are too long ago for this Receipt had none.
        while subscription.state.renews, subscription.details.renewal.next < today,
            subscription.details.renewal.next.adding(days: tolerance) < receipt.day
        { passRenewal() }

        let next = subscription.details.renewal.next
        let nextID = chargeID(forRenewalOn: next)
        let accepts = { [apart, limit = subscription.details.renewal.interval.sameChargeLimit] (entry: Entry) in
            entry.accepts(receipt, within: limit, apart: apart)
        }
        let known = entries.values
            .filter { abs($0.renewal.days(to: receipt.day)) <= tolerance && accepts($0) }
            .min { ($0.distance(to: receipt), $0.renewal, $0.charge.id) < ($1.distance(to: receipt), $1.renewal, $1.charge.id) }
        let distance = abs(next.days(to: receipt.day))
        let isForNext =
            distance <= tolerance && distance <= known?.distance(to: receipt) ?? .max
            && entries[nextID].map(accepts) ?? true

        guard receipt.price != nil else {
            // It may only announce a renewal, or say that there won't be one.
            if isForNext, subscription.state == .active, receipt.day >= next {
                add(receipt, id: nextID, renewal: next)
                if isAfter(receipt, stored.decisions.renewal) { renew(from: next, receipt) }
            } else if let known, known.charge.status == .expected, receipt.day >= known.renewal {
                add(receipt, id: known.charge.id, renewal: known.renewal)
            }
            return
        }

        if subscription.state == .trial, isAfter(receipt, stored.decisions.state) { subscription.state = .active }
        let movesSchedule = subscription.state == .active && isAfter(receipt, stored.decisions.renewal)
        if isForNext {
            add(receipt, id: nextID, renewal: next)
            if movesSchedule { renew(from: next, receipt) }
        } else if let known {
            add(receipt, id: known.charge.id, renewal: known.renewal)
        } else {
            let isNewest = entries.values.allSatisfy { $0.renewal < receipt.day }
            var id = Charge.renewalID(of: stored.id, on: receipt.day)
            if entries[id] != nil { id += "/\(receipt.source.emailID.hex)" }
            add(receipt, id: id, renewal: receipt.day)
            entries[id]!.isRenewal = false
            if movesSchedule, isNewest { renew(from: receipt.day, receipt) }
        }
    }

    private func isAfter(_ receipt: Evidence, _ decision: CalendarDay?) -> Bool {
        decision.map { receipt.day > $0 } ?? true
    }

    private mutating func add(_ receipt: Evidence, id: Charge.ID, renewal: CalendarDay) {
        // The amount of a new one is filled in with the prices.
        var entry = entries[id] ?? Entry(expected: id, of: stored, on: renewal)
        entry.receipts.append(receipt)
        entry.charge.status = .confirmed
        if receipt.price != nil || !entry.isSaved { entry.charge.day = receipt.localDay }
        entries[id] = entry
    }

    /// Goes on to the renewal after one that a Receipt was for.
    private mutating func renew(from day: CalendarDay, _ receipt: Evidence) {
        if let interval = receipt.newInterval { subscription.details.renewal.interval = interval }
        if subscription.details.renewal.next != day { subscription.details.renewal.next = day }
        subscription.details.renewal.advance()
    }

    /// Deals with the next renewal date, which passed without evidence.
    private mutating func passRenewal() {
        subscription.state = .active
        let day = subscription.details.renewal.next
        let id = chargeID(forRenewalOn: day)
        if entries[id] == nil { entries[id] = Entry(expected: id, of: stored, on: day) }
        subscription.details.renewal.advance()
    }

    /// Deals with every renewal date before today. The day itself still counts as upcoming, because its Receipt may
    /// yet arrive.
    private mutating func passRenewals(today: CalendarDay) {
        while subscription.details.renewal.next < today, subscription.state != .ended {
            if subscription.state.renews { passRenewal() } else { subscription.state = .ended }
        }
    }

    /// Just after a merge, the Charge for the next renewal may be one from before it.
    private func chargeID(forRenewalOn day: CalendarDay) -> Charge.ID {
        let id = Charge.renewalID(of: stored.id, on: day)
        guard entries[id] == nil, past != nil else { return id }
        return entries.values
            .filter { $0.isPast && abs($0.renewal.days(to: day)) <= subscription.details.renewal.interval.sameChargeLimit }
            .min { (abs($0.renewal.days(to: day)), $0.charge.id) < (abs($1.renewal.days(to: day)), $1.charge.id) }?
            .charge.id ?? id
    }

    // MARK: Prices

    /// Goes through the Charges in the order they were taken. A Receipt changes the price only if it says something
    /// else than the one before from the same Finding. Otherwise a price the owner corrected would be undone by every new Receipt.
    private mutating func applyPrices() {
        var price = stored.details.price
        var isFromReceipt = false
        var shown: [Finding.ID: Money] = [:]
        for entry in entries.values.sorted(by: { ($0.order, $0.charge.id) < ($1.order, $1.charge.id) }) {
            // The newest of each Finding.
            let read = Dictionary(entry.receipts.compactMap { receipt in receipt.readPrice.map { (receipt.finding, $0) } }) {
                $1
            }
            if entry.isSettled {
                shown.merge(read) { $1 }
                continue
            }
            guard let receipt = entry.receipts.last(where: { $0.price != nil }),
                let amount = entry.receipts.last(where: \.isPriceCorrected)?.price ?? receipt.price
            else {
                // A saved one keeps what was assumed then, unless a Receipt from before it shows another price.
                if !entry.isSaved || (isFromReceipt && entry.charge.status == .expected) {
                    entries[entry.charge.id]!.charge.amount = price
                }
                continue
            }
            entries[entry.charge.id]!.charge.amount = amount
            let before = price
            let isNew = read.contains { $1 != shown[$0] ?? price }
            shown.merge(read) { $1 }
            guard !isAfterCancelling(entry) else { continue }
            if isNew, isAfter(receipt, stored.decisions.price) { (price, isFromReceipt) = (amount, true) }

            let interval = entry.receipts.first { $0.newInterval != nil && isAfter($0, stored.decisions.renewal) }
            guard price != before || interval != nil else { continue }
            let current = subscription.details.renewal.interval
            changes.append(
                (
                    from: Notice.Terms(price: before, interval: interval?.oldInterval ?? current),
                    to: Notice.Terms(price: price, interval: interval?.newInterval ?? current), entry: entry
                ))
        }
        subscription.details.price = price
    }

    // MARK: Notices

    private func isAfterCancelling(_ entry: Entry) -> Bool {
        guard !stored.state.renews, let first = entry.receipts.first(where: { $0.price != nil }) else { return false }
        guard let cancelled = stored.decisions.state else { return true }
        // A renewal from before the owner cancelled may still get its Receipt afterwards.
        return first.day > cancelled && entry.renewal >= cancelled
    }

    func notices(seen: Set<Notice.ID>) -> [Notice] {
        let warnings = entries.values.filter(isAfterCancelling).compactMap { entry -> Notice? in
            let notices = entry.receipts.filter { $0.price != nil }.map {
                notice(.chargeAfterCancelling(entries[entry.charge.id]!.charge.amount), "cancelled", $0, entry)
            }
            // Another email about the same Charge is nothing new.
            return notices.contains { seen.contains($0.id) } ? nil : notices.last
        }
        let priceChanges = changes.map { change in
            notice(
                .priceChange(from: change.from, to: change.to), "price",
                change.entry.receipts.last { $0.price != nil }!, change.entry)
        }
        let unseen = priceChanges.lastIndex { seen.contains($0.id) }.map { priceChanges[($0 + 1)...] }
        let earlier = (past?.notices(seen: seen) ?? []).map {
            Notice(id: $0.id, subscriptionID: stored.id, kind: $0.kind, day: $0.day, link: $0.link)
        }
        return warnings + (unseen ?? priceChanges[...]) + earlier
    }

    private func notice(_ kind: Notice.Kind, _ name: String, _ receipt: Evidence, _ entry: Entry) -> Notice {
        Notice(
            id: "\(name)/\(stored.id.uuidString)/\(receipt.source.emailID.hex)", subscriptionID: stored.id, kind: kind,
            day: entry.charge.day, link: receipt.source.link)
    }
}

/// A Charge and the Receipts for it.
struct Entry {
    var charge: Charge
    /// The renewal date it is for, which can differ from the day it was taken.
    let renewal: CalendarDay
    /// The Findings of the Subscription it was taken for.
    var findings: Set<Finding.ID>
    private(set) var isSaved: Bool
    /// Whether the schedule has this renewal date. Otherwise it is a Charge in between.
    var isRenewal = true
    /// Oldest first.
    var receipts: [Evidence] = []
    /// For one from before a merge, how many Receipts it had by then.
    private var pastReceipts: Int?

    var isPast: Bool { pastReceipts != nil }

    /// Whether nothing was found for it since the merge.
    var isSettled: Bool { pastReceipts == receipts.count }

    /// From now on it only changes if there is another Receipt for it.
    mutating func settle() { (isSaved, pastReceipts) = (true, receipts.count) }

    init(charge: Charge, findings: Set<Finding.ID>) {
        (self.charge, self.findings) = (charge, findings)
        renewal = charge.renewal ?? charge.day
        isSaved = true
    }

    init(expected id: Charge.ID, of subscription: Subscription, on day: CalendarDay) {
        charge = Charge(
            id: id, itemID: subscription.id, day: day, amount: subscription.details.price, status: .expected)
        renewal = day
        findings = Set(subscription.sources.map(\.findingID))
        isSaved = false
    }

    /// Where it comes among the others, the same on every device.
    var order: CalendarDay { receipts.last { $0.price != nil }?.day ?? renewal }

    func distance(to receipt: Evidence) -> Int { abs(renewal.days(to: receipt.day)) }

    /// An invoice and a payment confirmation are for one Charge. Another amount on another day is another Charge.
    ///
    /// Receipts of another Finding, which a merge added, must also be for the same amount and from about the same day.
    func accepts(_ receipt: Evidence, within limit: Int, apart: Apart) -> Bool {
        let priced = receipts.filter { $0.price != nil }
        if priced.isEmpty, findings.contains(receipt.finding) { return true }
        if !apart.isEmpty, (priced.isEmpty ? findings : Set(priced.map(\.finding))).contains(where: { apart($0, receipt.finding) }) {
            return false
        }
        guard let price = receipt.readPrice else { return true }
        if let last = priced.last(where: { $0.finding == receipt.finding }) {
            return last.readPrice == price || last.day == receipt.day
        }
        if priced.isEmpty, charge.status == .expected { return true }
        return evidence.contains { abs($0.day.days(to: receipt.day)) <= limit && !$0.amounts.isDisjoint(with: receipt.amounts) }
    }

    /// When and for how much it was taken, according to each of its Receipts or else to the owner.
    var evidence: [(day: CalendarDay, amounts: Set<Money>)] {
        let priced = receipts.filter { $0.price != nil }
        if priced.isEmpty { return [(charge.day, [charge.amount])] }
        return priced.map { ($0.day, $0.amounts) }
    }
}

/// A Receipt that a Charge or a renewal follows from.
struct Evidence {
    let source: Receipt
    /// The day in UTC, so that devices in different time zones come to the same result.
    let day: CalendarDay
    /// The day for the owner.
    let localDay: CalendarDay
    /// Nil if the Receipt doesn't give it and the owner didn't fill it in.
    let price: Money?
    /// The price before the owner corrected it, to compare with other Receipts.
    let readPrice: Money?
    let isPriceCorrected: Bool
    let isTrial: Bool
    var finding: Finding.ID { source.findingID }
    /// As it was read, and as the owner corrected it.
    var amounts: Set<Money> { Set([readPrice, price].compactMap(\.self)) }
    /// Set if the Receipt says another interval than the ones before it from the same Finding.
    var oldInterval: RenewalInterval?
    var newInterval: RenewalInterval?

    /// Oldest first. Leaves out what is only announced, Trials, whose price is what they will cost later, and Receipts
    /// for nothing.
    static func sorted(_ receipts: [CorrectedReceipt], today: CalendarDay, timeZone: TimeZone) -> [Evidence] {
        var shown: [Finding.ID: RenewalInterval] = [:]
        return receipts.enumerated().map { index, corrected in
            let receipt = corrected.receipt
            return (
                index,
                Evidence(
                    source: receipt, day: CalendarDay(receipt.date, in: .gmt),
                    localDay: CalendarDay(receipt.date, in: timeZone), price: corrected.price,
                    readPrice: receipt.item.price ?? corrected.price, isPriceCorrected: corrected.isPriceCorrected,
                    isTrial: corrected.isTrial)
            )
        }
        .filter { $1.localDay <= today }
        .sorted { a, b in
            (a.1.day, a.1.source.date, a.1.source.emailID.value, a.0)
                < (b.1.day, b.1.source.date, b.1.source.emailID.value, b.0)
        }
        .compactMap { _, evidence in
            var evidence = evidence
            if let interval = evidence.source.item.renewal, (1...999).contains(interval.count) {
                if let shown = shown[evidence.finding], !shown.isSame(as: interval) {
                    (evidence.oldInterval, evidence.newInterval) = (shown, interval)
                }
                shown[evidence.finding] = interval
            }
            let isPaid = evidence.price.map { $0.amount > 0 } ?? true
            return isPaid && !evidence.isTrial ? evidence : nil
        }
    }
}

extension Charge {
    /// The renewal date in its id. Nil if it isn't for a renewal.
    fileprivate var renewal: CalendarDay? {
        let parts = id.split(separator: "/")
        return parts.count > 1 ? CalendarDay(String(parts[1])) : nil
    }
}
