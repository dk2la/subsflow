import Foundation
import SubsflowCore
import SwiftData

/// A Charge as it is stored. Released property names and meanings must not change, because CloudKit only allows
/// adding to them.
@Model
final class StoredCharge {
    var id = ""
    /// When it was last saved.
    var saved = Date.distantPast
    var itemID = UUID()
    /// Such as `2027-01-31`.
    var day = ""
    var amount = "0"
    var currency = ""
    var status = ""

    init(id: String) { self.id = id }

    /// Nil if the record can't be understood, such as one saved by a newer version of the app.
    var charge: Charge? {
        guard let amount = Decimal(stored: amount), let day = CalendarDay(day),
            let status = Charge.Status(rawValue: status)
        else { return nil }
        return Charge(id: id, itemID: itemID, day: day, amount: Money(amount, currency), status: status)
    }

    func update(from charge: Charge) {
        saved = Date()
        itemID = charge.itemID
        day = charge.day.description
        amount = charge.amount.amount.stored
        currency = charge.amount.currency
        status = charge.status.rawValue
    }

    /// Of several records for one Charge, one that is only expected gives way. Otherwise the latest wins.
    static func isBetter(_ a: StoredCharge, _ b: StoredCharge) -> Bool {
        let expected = Charge.Status.expected.rawValue
        return (a.status == expected) == (b.status == expected) ? a.saved > b.saved : b.status == expected
    }
}

extension SwiftDataStorage {
    public func charges() throws -> [Charge] {
        Dictionary(grouping: try modelContext.fetch(FetchDescriptor<StoredCharge>()), by: \.id).values
            .compactMap { $0.min(by: StoredCharge.isBetter)?.charge }
    }

    public func save(_ charge: Charge) throws {
        try write {
            let records = try records(ofCharge: charge.id)
            let record = records.first ?? StoredCharge(id: charge.id)
            if records.isEmpty { modelContext.insert(record) }
            record.update(from: charge)
            records.dropFirst().forEach(modelContext.delete)
        }
    }

    public func updateCharge(_ id: Charge.ID, _ change: @Sendable (inout Charge) -> Void) throws -> Bool {
        guard var charge = try records(ofCharge: id).first?.charge else { return false }
        change(&charge)
        try save(charge)
        return true
    }

    /// Adds the Charges whose ids aren't there yet. Call it inside `write`.
    func insertMissing(_ charges: [Charge]) throws {
        for charge in charges where try records(ofCharge: charge.id).isEmpty {
            let record = StoredCharge(id: charge.id)
            modelContext.insert(record)
            record.update(from: charge)
        }
    }

    /// Best first.
    private func records(ofCharge id: String) throws -> [StoredCharge] {
        try modelContext.fetch(FetchDescriptor(predicate: #Predicate { $0.id == id })).sorted(by: StoredCharge.isBetter)
    }
}
