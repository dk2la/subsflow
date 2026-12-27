import Foundation

/// A Subscription as it stands on a day: what the owner decided, brought up to date with its Receipts and the renewal
/// dates that passed.
///
/// It goes through everything in the order in which it happened: a Receipt counts from the day it is for, and a decision
/// from the day the owner made it. So it makes no difference when or in which order Receipts were found, or on which
/// device. Nothing of it is saved by itself, so it never replaces something the owner did.
struct Reconciliation {
    /// The Subscription as it was stored.
    private let stored: Subscription
    /// What was taken before it was merged, if it was.
    private let past: PastCharges?
    private let today: CalendarDay
    private(set) var subscription: Subscription
    private(set) var entries: [Charge.ID: Entry] = [:]
    /// The Charges that changed the price or interval, oldest first.
    private var changes: [TermsChange] = []

    // Where it has got to.

    /// How many of the owner's changes have been dealt with.
    private var step = 0
    /// Receipts dated up to these days don't change what the owner decided.
    private var renewalDecided: CalendarDay?
    private var stateDecided: CalendarDay?
    /// Nil while it renews.
    private var cancellation: Cancellation?
    /// The interval that each Finding showed when it last counted, and the latest one it showed at all.
    private(set) var countedIntervals: [Finding.ID: RenewalInterval] = [:]
    private var shownIntervals: [Finding.ID: RenewalInterval] = [:]
    /// Renewals that were announced.
    private(set) var plans: [Plan] = []
    /// The Charges of renewals it has gone past. None of them is for another renewal as well.
    private var dealtWith: Set<Charge.ID> = []
    /// Trials that started after it had Ended.
    private var laterTrials: [Evidence] = []

    /// Its Charges, with an expected one for each renewal that passed without evidence.
    var charges: [Charge] {
        entries.values.map(\.charge).map {
            Charge(id: $0.id, itemID: stored.id, day: $0.day, amount: $0.amount, status: $0.status)
        }
    }

    /// Findings whose Receipts are never for the same Charge, because the owner said so when merging.
    var apart: Apart { past?.apart ?? Apart() }

    /// A Charge to save for each renewal date it has dealt with. They are saved as expected: what a Receipt shows is
    /// always worked out from the Receipt.
    var passedRenewals: [Charge] {
        entries.values.filter { $0.isRenewal && !$0.isSaved && $0.renewal >= stored.details.renewal.next }.map {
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
        (self.stored, self.past, self.today, subscription) = (stored, past, today, stored)
        (renewalDecided, stateDecided) = (stored.decisions.renewal, stored.decisions.state)
        if !stored.state.renews {
            cancellation = Cancellation(day: stored.decisions.state, until: stored.decisions.state)
        }
        entries = past?.entries ?? [:]
        countedIntervals = past?.countedIntervals ?? [:]
        let findings = Set(stored.sources.map(\.findingID))
        for charge in saved {
            let entry = Entry(charge: charge, findings: findings, every: stored.details.renewal.interval)
            // Those from later on follow from what is stored, whatever was known when they were saved. An earlier version of
            // the app moved the renewal date on, so then nothing else tells the ones before it.
            let isKept = entry.renewal < stored.details.renewal.next && stored.merged?.kept.nextRenewal == nil
            if charge.status == .confirmed || isKept { entries[charge.id] = entry }
        }

        var waiting = Evidence.sorted(receipts, today: today, timeZone: timeZone)
        if let past { waiting.removeAll { $0.localDay <= past.end && !($0.announcedDay.map { $0 > past.end } ?? false) } }
        for change in stored.changes {
            let isBefore = { [cancellation] (receipt: Evidence) in
                guard receipt.day <= change.until else { return false }
                guard cancellation == nil, let new = Cancellation(change) else { return true }
                return new.isAfter(receipt)
            }
            for receipt in waiting.filter(isBefore) { apply(receipt) }
            waiting.removeAll(where: isBefore)
            passRenewals(before: change.day)
            apply(change)
        }
        for receipt in waiting { apply(receipt) }
        passRenewals(before: today)
        applyPrices()
    }

    private mutating func apply(_ change: OwnerChange) {
        step += 1
        if let state = change.state {
            if state.renews {
                // One that is taken up again starts from the first renewal date that is still to come.
                while !subscription.state.renews, subscription.details.renewal.next < change.day {
                    subscription.details.renewal.advance()
                }
                (cancellation, laterTrials) = (nil, [])
                for id in entries.keys { entries[id]!.isAfterCancelling = false }
            } else if cancellation == nil {
                cancellation = Cancellation(change)
                cancellation?.isOfTrial = subscription.state == .trial
            }
            subscription.state = state
            stateDecided = change.until
        }
        if let interval = change.interval {
            subscription.details.renewal.interval = interval
            renewalDecided = change.until
            countedIntervals.merge(shownIntervals) { $1 }
            for index in plans.indices { plans[index].givesInterval = false }
        }
        if let next = change.next {
            subscription.details.renewal = next.schedule(every: subscription.details.renewal.interval)
            renewalDecided = change.until
            for index in plans.indices { plans[index].givesDay = false }
        }
        if change.price != nil { for index in plans.indices { plans[index].givesPrice = false } }
    }

    // MARK: Renewals

    private var interval: RenewalInterval { subscription.details.renewal.interval }

    private mutating func apply(_ receipt: Evidence) {
        // One from before a merge was dealt with there.
        if let interval = receipt.interval, past.map({ receipt.localDay > $0.end }) ?? true {
            shownIntervals[receipt.finding] = interval
            if !isAfter(receipt, renewalDecided) { countedIntervals[receipt.finding] = interval }
        }
        switch receipt.kind {
        case .charge: break
        case .announcement(let day): return plan(receipt, for: day)
        case .trial: return noteTrial(receipt)
        case .nothing: return
        }

        // Renewals that are too long ago for this Receipt had none.
        while subscription.state.renews, subscription.details.renewal.next < today,
            subscription.details.renewal.next.adding(days: interval.tolerance) < receipt.day
        { passRenewal() }

        let next = subscription.details.renewal.next
        let accepts = { [apart, cancellation] (entry: Entry) in
            entry.accepts(receipt, apart: apart) && !(cancellation?.isBetween(entry, receipt) ?? false)
        }
        let known = entries.values
            .filter { abs($0.renewal.days(to: receipt.day)) <= $0.interval.tolerance && accepts($0) }
            .min { ($0.distance(to: receipt), $0.renewal, $0.charge.id) < ($1.distance(to: receipt), $1.renewal, $1.charge.id) }
        let nextID = chargeID(forRenewalOn: next, where: accepts)
        let distance = abs(next.days(to: receipt.day))
        let isForNext =
            distance <= interval.tolerance && distance <= known?.distance(to: receipt) ?? .max
            && entries[nextID].map(accepts) ?? true

        guard receipt.price != nil else {
            // It may only announce a renewal, or say that there won't be one.
            if isForNext, subscription.state == .active, receipt.day >= next {
                add(receipt, id: nextID, renewal: next)
                if isAfter(receipt, renewalDecided) { renew(from: next, receipt, nextID) }
            } else if let known, known.charge.status == .expected, receipt.day >= known.renewal {
                add(receipt, id: known.charge.id, renewal: known.renewal)
            }
            return
        }

        if subscription.state == .trial, isAfter(receipt, stateDecided) { subscription.state = .active }
        if isForNext {
            add(receipt, id: nextID, renewal: next)
            if movesSchedule(receipt, nextID) { renew(from: next, receipt, nextID) }
        } else if let known {
            add(receipt, id: known.charge.id, renewal: known.renewal)
            // The email before it about the same Charge may not have given the interval.
            let isLast = entries.values.allSatisfy { $0.renewal <= known.renewal }
            if isLast, newInterval(receipt) != nil, movesSchedule(receipt, known.charge.id) {
                renew(from: known.renewal, receipt, known.charge.id)
            }
        } else {
            // One for another interval can come right after the last Charge for the old one.
            let isUpgrade = newInterval(receipt) != nil
            let isNewest = entries.values.allSatisfy {
                $0.renewal < receipt.day || isUpgrade && !$0.receipts.isEmpty
            }
            var id = Charge.renewalID(of: stored.id, on: receipt.day)
            if entries[id] != nil { id += "/\(receipt.source.emailID.hex)" }
            add(receipt, id: id, renewal: receipt.day, isRenewal: false)
            if isNewest, movesSchedule(receipt, id) { renew(from: receipt.day, receipt, id) }
        }
    }

    /// Whether the renewal after a Charge is counted from it. Whatever was paid for before cancelling stays usable.
    private func movesSchedule(_ receipt: Evidence, _ id: Charge.ID) -> Bool {
        isAfter(receipt, renewalDecided)
            && (subscription.state == .active || cancellation != nil && !entries[id]!.isAfterCancelling)
    }

    private func isAfter(_ receipt: Evidence, _ decision: CalendarDay?) -> Bool {
        decision.map { receipt.day > $0 } ?? true
    }

    /// The interval a Receipt shows, if it is another one than that Finding showed before.
    private func newInterval(_ receipt: Evidence) -> RenewalInterval? {
        guard let interval = receipt.interval, let before = countedIntervals[receipt.finding] else { return nil }
        return interval.isSame(as: before) ? nil : interval
    }

    private mutating func add(_ receipt: Evidence, id: Charge.ID, renewal: CalendarDay, isRenewal: Bool = true) {
        // The amount of a new one is filled in with the prices.
        var entry = entries[id] ?? Entry(expected: id, of: subscription, on: renewal, step: step)
        if entries[id] == nil {
            entry.isRenewal = isRenewal
            if isRenewal { entry.announcement = plan(for: renewal) }
        }
        if receipt.price != nil {
            if let cancellation, !entry.receipts.contains(where: { $0.price != nil }) {
                entry.isAfterCancelling = cancellation.isWarned(of: receipt, for: entry)
            }
            entry.step = step
        }
        entry.receipts.append(receipt)
        entry.charge.status = .confirmed
        if receipt.price != nil || !entry.isSaved { entry.charge.day = receipt.localDay }
        entries[id] = entry
    }

    /// Goes on to the renewal after one that a Receipt was for.
    private mutating func renew(from day: CalendarDay, _ receipt: Evidence, _ id: Charge.ID) {
        count(receipt, for: id)
        dealtWith.insert(id)
        if subscription.details.renewal.next != day { subscription.details.renewal.next = day }
        subscription.details.renewal.advance()
        followPlans()
    }

    /// Lets the interval of a Receipt count, if it gives a new one.
    private mutating func count(_ receipt: Evidence, for id: Charge.ID) {
        if let new = newInterval(receipt) {
            if !new.isSame(as: interval) { entries[id]!.intervalChange = (interval, new) }
            subscription.details.renewal.interval = new
        }
        if let interval = receipt.interval { countedIntervals[receipt.finding] = interval }
    }

    /// Deals with the next renewal date, which passed without evidence.
    private mutating func passRenewal() {
        subscription.state = .active
        let day = subscription.details.renewal.next
        let id = chargeID(forRenewalOn: day)
        dealtWith.insert(id)
        if entries[id] == nil {
            entries[id] = Entry(expected: id, of: subscription, on: day, step: step)
            if let plan = plan(for: day) {
                entries[id]!.announcement = plan
                if plan.givesInterval { count(plan.receipt, for: id) }
            }
        }
        subscription.details.renewal.advance()
        followPlans()
    }

    /// Deals with every renewal date before a day. The day itself still counts as upcoming, because its Receipt may
    /// yet arrive.
    private mutating func passRenewals(before day: CalendarDay) {
        while subscription.details.renewal.next < day, subscription.state != .ended {
            if subscription.state.renews { passRenewal() } else { subscription.state = .ended }
        }
    }

    /// The Charge for the next renewal may have been saved for another day: just before a merge, or when the owner confirmed
    /// it before an announcement of the right day was found.
    private func chargeID(forRenewalOn day: CalendarDay, where matches: (Entry) -> Bool = { _ in true }) -> Charge.ID {
        let id = Charge.renewalID(of: stored.id, on: day)
        guard entries[id] == nil else { return id }
        return entries.values
            .filter {
                ($0.isPast || $0.isSaved && $0.charge.status == .confirmed) && !dealtWith.contains($0.charge.id) && matches($0)
                    && abs($0.renewal.days(to: day)) <= min($0.interval.tolerance, interval.tolerance)
            }
            .min { (abs($0.renewal.days(to: day)), $0.charge.id) < (abs($1.renewal.days(to: day)), $1.charge.id) }?
            .charge.id ?? id
    }

    // MARK: Announcements

    /// A renewal that an email announced. It says when it will be, how much it will cost and how often it renews from
    /// then on, except for what the owner decided later.
    struct Plan {
        let receipt: Evidence
        let day: CalendarDay
        var givesDay: Bool
        var givesPrice: Bool
        var givesInterval: Bool
    }

    private mutating func plan(_ receipt: Evidence, for day: CalendarDay) {
        guard subscription.state.renews else { return }
        // Renewals that had passed when it arrived, and that it isn't about, had no Receipt.
        while subscription.details.renewal.next < min(receipt.day, today),
            subscription.details.renewal.next.adding(days: interval.tolerance) < day
        { passRenewal() }

        let isLaterThanRenewal = isAfter(receipt, renewalDecided)
        // What one from before a merge gives depends on what the owner kept.
        let plan =
            past?.plan(for: receipt, on: day)
            ?? Plan(
                receipt: receipt, day: day, givesDay: isLaterThanRenewal,
                givesPrice: isAfter(receipt, stored.priceDecided(after: step)), givesInterval: isLaterThanRenewal)
        guard plan.givesDay || plan.givesPrice || plan.givesInterval else { return }
        plans.append(plan)
        var following = subscription.details.renewal
        following.advance()
        // Unless it is for a later renewal, this one is on another day than was thought.
        if plan.givesDay, day.adding(days: interval.tolerance) < following.next, subscription.details.renewal.next != day {
            subscription.details.renewal.next = day
        }
    }

    private func plan(for renewal: CalendarDay) -> Plan? {
        plans.last { abs($0.day.days(to: renewal)) <= interval.tolerance }
    }

    /// Moves the next renewal to the day that was announced for it.
    private mutating func followPlans() {
        guard let plan = plan(for: subscription.details.renewal.next), plan.givesDay,
            subscription.details.renewal.next != plan.day
        else { return }
        subscription.details.renewal.next = plan.day
    }

    // MARK: Prices

    private struct TermsChange {
        let from: Notice.Terms
        let to: Notice.Terms
        let entry: Entry
        /// The emails that show it, latest last.
        let evidence: [Evidence]
    }

    /// Goes through the Charges in the order they were taken. A Receipt changes the price only if it says something
    /// else than the one before from the same Finding. Otherwise a price the owner corrected would be undone by every
    /// new Receipt.
    private mutating func applyPrices() {
        var price = stored.details.price
        var decided = stored.decisions.price
        var isFromReceipt = false
        var shown: [Finding.ID: Money] = [:]
        var step = 0
        func decide(until end: Int) {
            for change in stored.changes[step..<end] {
                if let new = change.price { (price, decided, isFromReceipt) = (new, change.until, false) }
            }
            step = end
        }
        for entry in entries.values.sorted(by: { ($0.step, $0.order, $0.charge.id) < ($1.step, $1.order, $1.charge.id) }) {
            decide(until: entry.step)
            let evidence = entry.priceEvidence
            // The newest of each Finding.
            let read = Dictionary(evidence.compactMap { receipt in receipt.readPrice.map { (receipt.finding, $0) } }) { $1 }
            if entry.isSettled {
                shown.merge(read) { $1 }
                continue
            }
            let before = price
            var amount = price
            if let receipt = evidence.last, let new = evidence.last(where: \.isPriceCorrected)?.price ?? receipt.price {
                amount = new
                entries[entry.charge.id]!.charge.amount = amount
                let isNew = read.contains { $1 != shown[$0] ?? price }
                shown.merge(read) { $1 }
                if cancellation != nil, entry.isAfterCancelling { continue }
                // An announcement gives the price only if the owner hasn't decided it since.
                let isAnnounced = entry.receipts.allSatisfy { $0.price == nil }
                if isNew, isAnnounced || isAfter(receipt, decided) { (price, isFromReceipt) = (amount, true) }
                if isAnnounced { entries[entry.charge.id]!.charge.amount = price }
            } else if !entry.isSaved || (isFromReceipt && entry.charge.status == .expected) {
                // A saved one keeps what was assumed then, unless a Receipt from before it shows another price.
                entries[entry.charge.id]!.charge.amount = price
            }

            // What the owner decided since is nothing they still need to see.
            let later = stored.changes[entry.step...]
            let isNewPrice = price != before && !later.contains { $0.price != nil }
            let newInterval = later.contains { $0.interval != nil } ? nil : entry.intervalChange
            guard isNewPrice || newInterval != nil else { continue }
            let same = entry.evidence(for: amount)
            changes.append(
                TermsChange(
                    from: Notice.Terms(price: isNewPrice ? before : price, interval: newInterval?.from ?? entry.interval),
                    to: Notice.Terms(price: price, interval: newInterval?.to ?? entry.interval),
                    entry: entries[entry.charge.id]!, evidence: same))
        }
        decide(until: stored.changes.count)
        subscription.details.price = price
    }

    // MARK: Notices

    private mutating func noteTrial(_ receipt: Evidence) {
        guard let cancellation, !cancellation.isAfter(receipt),
            subscription.state == .ended || subscription.details.renewal.next < receipt.day
        else { return }
        laterTrials.append(receipt)
    }

    func notices(seen: Set<Notice.ID>) -> [Notice] {
        let warnings = entries.values.filter { cancellation != nil && $0.isAfterCancelling }.compactMap { entry -> Notice? in
            let notices = entry.receipts.filter { $0.price != nil }.map {
                notice(.chargeAfterCancelling(entry.charge.amount), "cancelled", $0, on: entry.charge.day)
            }
            // Another email about the same Charge is nothing new.
            return notices.contains { seen.contains($0.id) } ? nil : notices.last
        }
        let priceChanges = changes.map { change in
            change.evidence.map {
                notice(.priceChange(from: change.from, to: change.to), "price", $0, on: change.entry.charge.day)
            }
        }
        let unseen = priceChanges.lastIndex { $0.contains { seen.contains($0.id) } }.map { priceChanges[($0 + 1)...] }
        // Several emails may be about one Trial.
        let trials = laterTrials.map { notice(.trialAfterEnding, "trial", $0, on: $0.localDay) }
        let unseenTrials = trials.lastIndex { seen.contains($0.id) }.map { trials[($0 + 1)...] } ?? trials[...]
        let earlier = (past?.notices(seen: seen) ?? []).map {
            Notice(id: $0.id, subscriptionID: stored.id, kind: $0.kind, day: $0.day, link: $0.link)
        }
        return warnings + (unseen ?? priceChanges[...]).compactMap(\.last) + unseenTrials.suffix(1) + earlier
    }

    private func notice(_ kind: Notice.Kind, _ name: String, _ receipt: Evidence, on day: CalendarDay) -> Notice {
        Notice(
            id: "\(name)/\(stored.id.uuidString)/\(receipt.source.emailID.hex)", subscriptionID: stored.id, kind: kind,
            day: day, link: receipt.source.link)
    }
}

/// When the owner recorded that it doesn't renew any more.
private struct Cancellation {
    /// Where the owner was. Nil if it isn't known.
    let day: CalendarDay?
    /// The later of that day and the one in UTC, in which Receipts count.
    let until: CalendarDay?
    /// Nil if only the day is known.
    let time: Date?
    /// Whether it was a Trial, so that the owner wasn't paying yet.
    var isOfTrial = false

    init(day: CalendarDay?, until: CalendarDay?, time: Date? = nil) {
        (self.day, self.until, self.time) = (day, until, time)
    }

    /// Nil if a change is something else.
    init?(_ change: OwnerChange) {
        guard let state = change.state, !state.renews else { return nil }
        self.init(day: change.day, until: change.until, time: change.time)
    }

    /// Whether the owner cancelled after a Receipt for certain.
    func isAfter(_ receipt: Evidence) -> Bool {
        guard let day, let until else { return false }
        guard let time else { return receipt.day <= until }
        if receipt.arrived <= time { return true }
        // The email came later, but it may be about an earlier day.
        return receipt.givesDay && receipt.day < min(day, CalendarDay(time, in: .gmt))
    }

    /// Whether the owner should hear about a Charge. If both were on one day and it isn't clear which came first, they
    /// should, unless it is for a renewal that was due by then and that they were paying for.
    func isWarned(of receipt: Evidence, for entry: Entry) -> Bool {
        if isAfter(receipt) { return false }
        guard entry.isRenewal, !isOfTrial, time != nil, let day, let until else { return true }
        return entry.renewal > day || receipt.day > until
    }

    /// Whether the owner cancelled after a Charge and before a Receipt that isn't clearly for the same one. A Charge after
    /// cancelling must never be hidden by one from before.
    func isBetween(_ entry: Entry, _ receipt: Evidence) -> Bool {
        guard entry.charge.status == .confirmed, !entry.isAfterCancelling, receipt.price != nil, !isAfter(receipt) else {
            return false
        }
        return !entry.evidence.contains { $0.day == receipt.day && !$0.amounts.isDisjoint(with: receipt.amounts) }
    }
}
