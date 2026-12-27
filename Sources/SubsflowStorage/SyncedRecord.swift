import Foundation
import SwiftData

/// A record that syncs through iCloud.
///
/// iCloud doesn't know what the owner did last: when two devices change one record, it keeps whichever change
/// arrives last. So a device only ever changes records it created itself, and never deletes any. A thing that was
/// changed on two devices has two records with the same key. Reading picks the right one, by the same rule on
/// every device.
protocol SyncedRecord: PersistentModel {
    associatedtype Key: Hashable
    /// What the record is about. Records of one thing have the same key.
    var key: Key { get }
    /// The device that created the record. Empty in one saved before the app could sync.
    var writer: String { get set }
    /// When it was last saved.
    var saved: Date { get set }
    /// Whether the owner deleted what the record is about. Not `deleted`, which the database uses itself.
    var removed: Bool { get set }
    /// A higher one counts, even if it is older.
    var standing: Standing { get }
}

enum Standing: Int {
    /// The app worked it out by itself, and any other record knows better.
    case givesWay
    case usual
    /// The owner confirmed what the app worked out.
    case confirmed
}

extension SyncedRecord {
    var standing: Standing { .usual }

    /// Whether this record counts rather than another with the same key.
    func wins(over other: Self) -> Bool {
        (standing.rawValue, saved, writer) > (other.standing.rawValue, other.saved, other.writer)
    }
}

extension Sequence where Element: SyncedRecord {
    /// The record that counts, unless it says that the thing was deleted.
    var current: Element? {
        let best = self.min { $0.wins(over: $1) }
        return best?.removed == true ? nil : best
    }
}

extension SwiftDataStorage {
    /// The record that counts of each thing that wasn't deleted.
    func current<Record: SyncedRecord>(_: Record.Type) throws -> [Record] {
        Dictionary(grouping: try modelContext.fetch(FetchDescriptor<Record>()), by: \.key).values.compactMap(\.current)
    }

    /// All records that match, whichever device wrote them.
    func records<Record: SyncedRecord>(_ predicate: Predicate<Record>) throws -> [Record] {
        try modelContext.fetch(FetchDescriptor(predicate: predicate))
    }

    /// Changes this device's record of a thing, or adds one, and makes it the latest. Call it inside `write`.
    ///
    /// - Parameters:
    ///   - records: all records of the thing.
    ///   - new: an empty record of it.
    func put<Record: SyncedRecord>(
        among records: [Record], new: @autoclosure () -> Record, _ change: (Record) throws -> Void
    ) throws {
        let own: Record
        if let existing = records.first(where: { $0.writer == writer }) {
            own = existing
        } else {
            own = new()
            own.writer = writer
            modelContext.insert(own)
        }
        // Later than all this device has seen, even if its clock is behind the other's.
        let latest = records.map(\.saved).max() ?? .distantPast
        own.saved = max(Date(), latest.addingTimeInterval(0.001))
        own.removed = false
        try change(own)
    }
}
