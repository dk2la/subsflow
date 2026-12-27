import Foundation
import SubsflowCore
import SwiftData

/// A connected Mailbox as it is stored, without its password or key. Released property names and meanings must
/// not change, because CloudKit only allows adding to them.
@Model
final class StoredMailbox {
    var address = ""
    /// When it was last saved. The latest of several records for one Mailbox wins.
    var saved = Date.distantPast
    var connection = ""
    var lastScan: Date?

    init(address: String) { self.address = address }

    /// Nil if the record can't be understood, such as one saved by a newer version of the app.
    var mailbox: ConnectedMailbox? {
        MailboxConnection(rawValue: connection).map {
            ConnectedMailbox(address: address, connection: $0, lastScan: lastScan)
        }
    }
}

extension SwiftDataStorage {
    public func mailboxes() throws -> [ConnectedMailbox] {
        let newestFirst = FetchDescriptor<StoredMailbox>(sortBy: [SortDescriptor(\.saved, order: .reverse)])
        var seen = Set<String>()
        return try modelContext.fetch(newestFirst).filter { seen.insert($0.address).inserted }.compactMap(\.mailbox)
    }

    public func save(_ mailbox: ConnectedMailbox) throws {
        try write {
            let records = try records(ofMailbox: mailbox.address)
            let record = records.first ?? StoredMailbox(address: mailbox.address)
            if records.isEmpty { modelContext.insert(record) }
            record.saved = Date()
            record.connection = mailbox.connection.rawValue
            record.lastScan = mailbox.lastScan
            records.dropFirst().forEach(modelContext.delete)
        }
    }

    public func updateMailbox(
        _ address: ConnectedMailbox.ID, _ change: @Sendable (inout ConnectedMailbox) -> Void
    ) throws -> Bool {
        guard var mailbox = try records(ofMailbox: address).first?.mailbox else { return false }
        change(&mailbox)
        try save(mailbox)
        return true
    }

    public func removeMailbox(_ address: ConnectedMailbox.ID) throws {
        try write { try records(ofMailbox: address).forEach(modelContext.delete) }
    }

    /// Newest first.
    private func records(ofMailbox address: String) throws -> [StoredMailbox] {
        try modelContext.fetch(
            FetchDescriptor(
                predicate: #Predicate { $0.address == address }, sortBy: [SortDescriptor(\.saved, order: .reverse)]))
    }
}
