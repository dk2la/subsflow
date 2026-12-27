import Foundation
import SubsflowCore
import SwiftData

/// A Subscription as it is stored. Released property names and meanings must not change, because CloudKit
/// only allows adding to them.
@Model
final class StoredSubscription {
    var id = UUID()
    /// When it was last saved. The latest of several records for one Subscription wins.
    var saved = Date.distantPast
    var name = ""
    /// Text, because the database would round a decimal number.
    var amount = "0"
    var currency = ""
    var intervalCount = 1
    var intervalUnit = ""
    /// Such as `2027-01-31`.
    var nextRenewal = ""
    var renewalDayOfMonth = 1
    var category = ""

    init(id: UUID) { self.id = id }

    /// Nil if the record can't be understood, such as one saved by a newer version of the app.
    var subscription: Subscription? {
        guard let amount = Decimal(string: amount, locale: Self.locale),
            let unit = RenewalInterval.Unit(rawValue: intervalUnit),
            let next = CalendarDay(nextRenewal),
            let category = SubsflowCore.Category(rawValue: category)
        else { return nil }
        return Subscription(
            id: id,
            details: SubscriptionDetails(
                name: name, price: Money(amount, currency),
                renewal: RenewalSchedule(
                    every: RenewalInterval(intervalCount, unit), next: next, dayOfMonth: renewalDayOfMonth),
                category: category))
    }

    func update(from subscription: Subscription) {
        let details = subscription.details
        saved = Date()
        name = details.name
        amount = NSDecimalNumber(decimal: details.price.amount).description(withLocale: Self.locale)
        currency = details.price.currency
        intervalCount = details.renewal.interval.count
        intervalUnit = details.renewal.interval.unit.rawValue
        nextRenewal = details.renewal.next.description
        renewalDayOfMonth = details.renewal.dayOfMonth
        category = details.category.rawValue
    }

    private static let locale = Locale(identifier: "en_US_POSIX")
}

extension SwiftDataStorage {
    public func subscriptions() throws -> [Subscription] {
        let newestFirst = FetchDescriptor<StoredSubscription>(sortBy: [SortDescriptor(\.saved, order: .reverse)])
        var seen = Set<UUID>()
        return try modelContext.fetch(newestFirst).filter { seen.insert($0.id).inserted }.compactMap(\.subscription)
    }

    public func save(_ subscription: Subscription) throws {
        try write {
            let records = try records(of: subscription.id)
            let record = records.first ?? StoredSubscription(id: subscription.id)
            if records.isEmpty { modelContext.insert(record) }
            record.update(from: subscription)
            records.dropFirst().forEach(modelContext.delete)
        }
    }

    public func updateSubscription(
        _ id: Subscription.ID, _ change: @Sendable (inout Subscription) -> Void
    ) throws -> Bool {
        guard var subscription = try records(of: id).first?.subscription else { return false }
        change(&subscription)
        try save(subscription)
        return true
    }

    /// Newest first.
    private func records(of id: UUID) throws -> [StoredSubscription] {
        try modelContext.fetch(
            FetchDescriptor(predicate: #Predicate { $0.id == id }, sortBy: [SortDescriptor(\.saved, order: .reverse)]))
    }
}
