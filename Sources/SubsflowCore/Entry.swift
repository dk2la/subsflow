/// A Charge and the Receipts for it.
struct Entry {
    var charge: Charge
    /// The renewal date it is for, which can differ from the day it was taken.
    let renewal: CalendarDay
    /// The interval at which it renewed then. How far a Receipt can be from it doesn't depend on later changes.
    let interval: RenewalInterval
    /// The Findings of the Subscription it was taken for.
    var findings: Set<Finding.ID>
    private(set) var isSaved: Bool
    /// Whether the schedule has this renewal date. Otherwise it is a Charge in between.
    var isRenewal = true
    /// Oldest first.
    var receipts: [Evidence] = []
    /// What said that this renewal would come.
    var announcement: Reconciliation.Plan?
    /// Set if the interval is another one from this Charge on.
    var intervalChange: (from: RenewalInterval, to: RenewalInterval)?
    /// Whether it was taken although the owner had cancelled.
    var isAfterCancelling = false
    /// How many of the owner's changes came before it.
    var step = 0
    /// For one from before a merge, how many Receipts it had by then.
    private var pastReceipts: Int?

    var isPast: Bool { pastReceipts != nil }

    /// Whether nothing was found for it since the merge.
    var isSettled: Bool { pastReceipts == receipts.count }

    /// From now on it only changes if there is another Receipt for it.
    mutating func settle() {
        (isSaved, pastReceipts) = (true, receipts.count)
        (step, intervalChange, isAfterCancelling) = (0, nil, false)
    }

    init(charge: Charge, findings: Set<Finding.ID>, every interval: RenewalInterval) {
        (self.charge, self.findings, self.interval) = (charge, findings, interval)
        renewal = charge.renewal ?? charge.day
        isSaved = true
    }

    init(expected id: Charge.ID, of subscription: Subscription, on day: CalendarDay, step: Int) {
        charge = Charge(
            id: id, itemID: subscription.id, day: day, amount: subscription.details.price, status: .expected)
        renewal = day
        interval = subscription.details.renewal.interval
        findings = Set(subscription.sources.map(\.findingID))
        isSaved = false
        self.step = step
    }

    /// Where it comes among the others, the same on every device.
    var order: CalendarDay { receipts.last { $0.price != nil }?.day ?? renewal }

    /// What says how much it was, oldest first. An announcement counts only as long as there is no Receipt.
    var priceEvidence: [Evidence] {
        let priced = receipts.filter { $0.price != nil }
        guard priced.isEmpty, !isSaved, let announcement, announcement.givesPrice, announcement.receipt.price != nil else {
            return priced
        }
        return [announcement.receipt]
    }

    /// The emails that show this amount, the announcement first.
    func evidence(for amount: Money) -> [Evidence] {
        let all = [announcement?.receipt].compactMap(\.self) + receipts.filter { $0.price != nil }
        let same = all.filter { $0.amounts.contains(amount) }
        return same.isEmpty ? Array(([announcement?.receipt].compactMap(\.self) + receipts).suffix(1)) : same
    }

    func distance(to receipt: Evidence) -> Int { abs(renewal.days(to: receipt.day)) }

    /// An invoice and a payment confirmation are for one Charge. Another amount on another day is another Charge, and
    /// so is another amount for another interval.
    ///
    /// Receipts of another Finding, which a merge added, must also be for the same amount and from about the same day.
    func accepts(_ receipt: Evidence, apart: Apart) -> Bool {
        let priced = receipts.filter { $0.price != nil }
        if priced.isEmpty, findings.contains(receipt.finding) { return true }
        if !apart.isEmpty, (priced.isEmpty ? findings : Set(priced.map(\.finding))).contains(where: { apart($0, receipt.finding) }) {
            return false
        }
        guard let price = receipt.readPrice else { return true }
        if let last = priced.last(where: { $0.finding == receipt.finding }) {
            if last.readPrice == price { return true }
            let isForAnother = last.interval.flatMap { last in receipt.interval.map { !$0.isSame(as: last) } } ?? false
            return last.day == receipt.day && !isForAnother
        }
        if priced.isEmpty, charge.status == .expected { return true }
        return evidence.contains {
            abs($0.day.days(to: receipt.day)) <= interval.sameChargeLimit && !$0.amounts.isDisjoint(with: receipt.amounts)
        }
    }

    /// When and for how much it was taken, according to each of its Receipts or else to the owner.
    var evidence: [(day: CalendarDay, amounts: Set<Money>)] {
        let priced = receipts.filter { $0.price != nil }
        if priced.isEmpty { return [(charge.day, [charge.amount])] }
        return priced.map { ($0.day, $0.amounts) }
    }
}

extension Charge {
    /// The renewal date in its id. Nil if it isn't for a renewal.
    fileprivate var renewal: CalendarDay? {
        let parts = id.split(separator: "/")
        return parts.count > 1 ? CalendarDay(String(parts[1])) : nil
    }
}
