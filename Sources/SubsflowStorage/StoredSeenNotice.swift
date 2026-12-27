import Foundation
import SubsflowCore
import SwiftData

/// Says that the owner has seen a Notice. Apart from the Subscription, so that seeing one never replaces an edit.
/// Released property names and meanings must not change, because CloudKit only allows adding to them.
@Model
final class StoredSeenNotice: SyncedRecord {
    /// The id of the `Notice`.
    var id = ""
    var writer = ""
    var saved = Date.distantPast
    var removed = false

    init(id: String) { self.id = id }

    var key: String { id }
}

extension SwiftDataStorage {
    public func seenNotices() throws -> Set<Notice.ID> { Set(try current(StoredSeenNotice.self).map(\.id)) }

    public func setSeen(_ isSeen: Bool, _ id: Notice.ID) throws {
        let records: [StoredSeenNotice] = try records(#Predicate { $0.id == id })
        guard (records.current != nil) != isSeen else { return }
        try write { try put(among: records, new: StoredSeenNotice(id: id)) { $0.removed = !isSeen } }
    }
}
