import Foundation
import SubsflowCore
import SwiftData

/// A Charge as it is stored. Released property names and meanings must not change, because CloudKit only allows
/// adding to them.
@Model
final class StoredCharge: SyncedRecord {
    var id = ""
    var writer = ""
    var saved = Date.distantPast
    var removed = false
    var itemID = UUID()
    /// Such as `2027-01-31`.
    var day = ""
    var amount = "0"
    var currency = ""
    var status = ""

    init(id: String) { self.id = id }

    var key: String { id }

    /// An expected Charge is only assumed. So is that it was taken back, which another device may know better.
    var givesWay: Bool { status == Charge.Status.expected.rawValue }

    /// Nil if the record can't be understood, such as one saved by a newer version of the app.
    var charge: Charge? {
        guard let amount = Decimal(stored: amount), let day = CalendarDay(day),
            let status = Charge.Status(rawValue: status)
        else { return nil }
        return Charge(id: id, itemID: itemID, day: day, amount: Money(amount, currency), status: status)
    }

    func update(from charge: Charge) {
        itemID = charge.itemID
        day = charge.day.description
        amount = charge.amount.amount.stored
        currency = charge.amount.currency
        status = charge.status.rawValue
    }
}

extension SwiftDataStorage {
    public func charges() throws -> [Charge] { try current(StoredCharge.self).compactMap(\.charge) }

    public func save(_ charge: Charge) throws {
        try write { try put(charge, among: records(ofCharge: charge.id)) }
    }

    public func updateCharge(_ id: Charge.ID, _ change: @Sendable (inout Charge) -> Void) throws -> Bool {
        let records = try records(ofCharge: id)
        guard var charge = records.current?.charge else { return false }
        change(&charge)
        try write { try put(charge, among: records) }
        return true
    }

    public func deleteCharges(_ ids: Set<Charge.ID>) throws { try write { try delete(ids) { _ in true } } }

    /// Adds the Charges whose ids aren't there yet, or were deleted. Call it inside `write`.
    func insertMissing(_ charges: [Charge]) throws {
        for charge in charges {
            let records = try records(ofCharge: charge.id)
            if records.current == nil { try put(charge, among: records) }
        }
    }

    /// Deletes those of the Charges that match. Call it inside `write`.
    func delete(_ ids: Set<Charge.ID>, where matches: (Charge) -> Bool) throws {
        for id in ids {
            let records = try records(ofCharge: id)
            guard let charge = records.current?.charge, matches(charge) else { continue }
            try put(among: records, new: StoredCharge(id: id)) {
                // Its status decides which records of other devices the deletion wins over.
                $0.update(from: charge)
                $0.removed = true
            }
        }
    }

    /// Call it inside `write`.
    private func put(_ charge: Charge, among records: [StoredCharge]) throws {
        try put(among: records, new: StoredCharge(id: charge.id)) { $0.update(from: charge) }
    }

    private func records(ofCharge id: String) throws -> [StoredCharge] { try records(#Predicate { $0.id == id }) }
}
