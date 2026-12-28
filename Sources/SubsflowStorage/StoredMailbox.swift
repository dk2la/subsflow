import Foundation
import SubsflowCore
import SwiftData

/// A Mailbox the owner connected, as it is stored, without its password or key. Released property names and meanings
/// must not change, because CloudKit only allows adding to them.
@Model
final class StoredMailbox: SyncedRecord {
    var address = ""
    var writer = ""
    var saved = Date.distantPast
    var removed = false
    /// The name of a `MailboxConnection`.
    var connection = ""
    /// Composio's id for the connection. Not a secret.
    var composioAccount: String?

    init(address: String) { self.address = address }

    var key: String { address }
}

extension StoredMailbox {
    /// Nil if it can't be understood. The names are stored, so they never change.
    fileprivate var mailboxConnection: MailboxConnection? {
        get {
            switch connection {
            case "appPassword": .appPassword
            case "composio": composioAccount.map { .composio(account: $0) }
            default: nil
            }
        }
        set {
            switch newValue {
            case .appPassword: (connection, composioAccount) = ("appPassword", nil)
            case .composio(let account): (connection, composioAccount) = ("composio", account)
            case nil: (connection, composioAccount) = ("", nil)
            }
        }
    }
}

/// When a Mailbox was last Scanned. Apart from `StoredMailbox`, so that a Scan on one device never undoes what the
/// owner did with the Mailbox on another.
@Model
final class StoredLastScan: SyncedRecord {
    var address = ""
    var writer = ""
    var saved = Date.distantPast
    var removed = false
    var time = Date.distantPast

    init(address: String) { self.address = address }

    var key: String { address }
}

extension SwiftDataStorage {
    /// Leaves out those that can't be understood, such as ones connected by a newer version of the app.
    public func mailboxes() throws -> [ConnectedMailbox] {
        let scans = Dictionary(uniqueKeysWithValues: try current(StoredLastScan.self).map { ($0.address, $0.time) })
        return try current(StoredMailbox.self).compactMap { record in
            record.mailboxConnection.map {
                ConnectedMailbox(address: record.address, connection: $0, lastScan: scans[record.address])
            }
        }
    }

    public func connectMailbox(_ address: ConnectedMailbox.ID, through connection: MailboxConnection) throws {
        try write {
            try put(among: records(ofMailbox: address), new: StoredMailbox(address: address)) {
                $0.mailboxConnection = connection
            }
        }
    }

    public func disconnectMailbox(_ address: ConnectedMailbox.ID) throws {
        let records = try records(ofMailbox: address)
        guard records.current != nil else { return }
        try write { try put(among: records, new: StoredMailbox(address: address)) { $0.removed = true } }
    }

    public func saveLastScan(of address: ConnectedMailbox.ID, _ time: Date) throws {
        let records: [StoredLastScan] = try records(#Predicate { $0.address == address })
        try write { try put(among: records, new: StoredLastScan(address: address)) { $0.time = time } }
    }

    private func records(ofMailbox address: String) throws -> [StoredMailbox] {
        try records(#Predicate { $0.address == address })
    }
}
