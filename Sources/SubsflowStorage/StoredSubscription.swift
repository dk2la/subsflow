import Foundation
import SubsflowCore
import SwiftData

/// A Subscription as it is stored. Released property names and meanings must not change, because CloudKit
/// only allows adding to them.
@Model
final class StoredSubscription: SyncedRecord, StoresSource {
    var id = UUID()
    var writer = ""
    var saved = Date.distantPast
    var removed = false
    var name = ""
    var amount = "0"
    var currency = ""
    var intervalCount = 1
    var intervalUnit = ""
    /// Such as `2027-01-31`.
    var nextRenewal = ""
    var renewalDayOfMonth = 1
    var category = ""
    var state = SubscriptionState.active.rawValue
    /// Nil for the known link, empty if the owner removed it, and otherwise the address the owner entered.
    var cancellationLink: String?
    var remindersAreOff = false
    /// Nil for the standard number of days, as is the next one.
    var trialReminderDays: Int?
    var renewalReminderDays: Int?
    /// Both empty if the owner entered it by hand.
    var sourceMailbox = ""
    var sourceFinding = ""
    var sourceCorrection = Data()
    var sourceDismissedUntil: Date?
    /// Any others that a merge added, as JSON. Empty if there are none.
    var otherSources = Data()
    /// The last day the owner decided each of these, such as `2027-01-31`.
    var priceDecided = ""
    var renewalDecided = ""
    var stateDecided = ""
    /// The ids of the Subscriptions it was merged from, separated by commas. Empty if it wasn't.
    var mergedIDs = ""
    /// Such as `2027-01-31`.
    var mergedOn = ""
    var mergedCountsBoth = false
    /// Which of them some details were kept from, as JSON.
    var mergedKept = Data()
    /// What the owner decided after they started tracking it, as JSON. The details above are the ones it started with.
    var ownerChanges = Data()

    init(id: UUID) { self.id = id }

    var key: UUID { id }

    /// Nil if the record can't be understood, such as one saved by a newer version of the app.
    var subscription: Subscription? {
        guard let amount = Decimal(stored: amount),
            let unit = RenewalInterval.Unit(rawValue: intervalUnit),
            let next = CalendarDay(nextRenewal),
            let category = SubsflowCore.Category(rawValue: category),
            let state = SubscriptionState(rawValue: state),
            let changes = ownerChanges.isEmpty ? [] : try? JSONDecoder().decode([OwnerChange].self, from: ownerChanges)
        else { return nil }
        var subscription = Subscription(
            id: id,
            details: SubscriptionDetails(
                name: name, price: Money(amount, currency),
                renewal: RenewalSchedule(
                    every: RenewalInterval(intervalCount, unit), next: next, dayOfMonth: renewalDayOfMonth),
                category: category, cancellationLink: storedCancellationLink),
            state: state,
            reminders: ReminderChoices(
                isOff: remindersAreOff, trialDays: trialReminderDays, renewalDays: renewalReminderDays),
            decisions: decisions)
        subscription.sources = sources
        subscription.merged = merged
        subscription.changes = changes
        return subscription
    }

    private var decisions: OwnerDecisions {
        let decisions = OwnerDecisions(
            price: CalendarDay(priceDecided), renewal: CalendarDay(renewalDecided), state: CalendarDay(stateDecided))
        // One confirmed before these were kept was last saved by something the owner did.
        let isUnknown = decisions == OwnerDecisions() && !sourceFinding.isEmpty
        return isUnknown ? OwnerDecisions(on: CalendarDay(saved, in: .gmt)) : decisions
    }

    private var merged: MergedSubscriptions? {
        let ids = mergedIDs.split(separator: ",").compactMap { UUID(uuidString: String($0)) }
        guard !ids.isEmpty else { return nil }
        return MergedSubscriptions(
            ids, on: CalendarDay(mergedOn) ?? CalendarDay(saved, in: .gmt), countsBoth: mergedCountsBoth,
            kept: (try? JSONDecoder().decode(MergedSubscriptions.Kept.self, from: mergedKept)) ?? .init())
    }

    /// An address that can't be used falls back to the known link.
    private var storedCancellationLink: CancellationLink {
        guard let cancellationLink else { return .known }
        return cancellationLink.isEmpty ? .removed : WebLink(cancellationLink).map(CancellationLink.own) ?? .known
    }

    func update(from subscription: Subscription) {
        let details = subscription.details
        name = details.name
        amount = details.price.amount.stored
        currency = details.price.currency
        intervalCount = details.renewal.interval.count
        intervalUnit = details.renewal.interval.unit.rawValue
        nextRenewal = details.renewal.next.description
        renewalDayOfMonth = details.renewal.dayOfMonth
        category = details.category.rawValue
        state = subscription.state.rawValue
        cancellationLink =
            switch details.cancellationLink {
            case .known: nil
            case .removed: ""
            case .own(let link): link.text
            }
        remindersAreOff = subscription.reminders.isOff
        trialReminderDays = subscription.reminders.trialDays
        renewalReminderDays = subscription.reminders.renewalDays
        sources = subscription.sources
        priceDecided = subscription.decisions.price?.description ?? ""
        renewalDecided = subscription.decisions.renewal?.description ?? ""
        stateDecided = subscription.decisions.state?.description ?? ""
        ownerChanges = subscription.changes.isEmpty ? Data() : (try? JSONEncoder().encode(subscription.changes)) ?? Data()
        mergedIDs = subscription.merged?.ids.map(\.uuidString).joined(separator: ",") ?? ""
        mergedOn = subscription.merged?.day.description ?? ""
        mergedCountsBoth = subscription.merged?.countsBoth ?? false
        mergedKept = subscription.merged.flatMap { try? JSONEncoder().encode($0.kept) } ?? Data()
    }
}

extension SwiftDataStorage {
    public func subscriptions() throws -> [Subscription] {
        try current(StoredSubscription.self).compactMap(\.subscription)
    }

    public func save(_ subscription: Subscription) throws {
        try write { try put(subscription, among: records(of: subscription.id)) }
    }

    public func updateSubscription(
        _ id: Subscription.ID, _ change: @Sendable (inout Subscription) throws -> [Charge]
    ) throws -> Bool {
        let records = try records(of: id)
        guard var subscription = records.current?.subscription else { return false }
        let charges = try change(&subscription)
        try write {
            try put(subscription, among: records)
            try insertMissing(charges)
        }
        return true
    }

    public func deleteSubscription(_ id: Subscription.ID) throws -> Bool {
        let records = try records(of: id)
        guard records.current != nil else { return false }
        try write { try put(among: records, new: StoredSubscription(id: id)) { $0.removed = true } }
        return true
    }

    /// Call it inside `write`.
    private func put(_ subscription: Subscription, among records: [StoredSubscription]) throws {
        try put(among: records, new: StoredSubscription(id: subscription.id)) { $0.update(from: subscription) }
    }

    private func records(of id: UUID) throws -> [StoredSubscription] { try records(#Predicate { $0.id == id }) }
}
