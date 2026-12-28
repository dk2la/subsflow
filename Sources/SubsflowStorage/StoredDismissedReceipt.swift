import Foundation
import SubsflowCore
import SwiftData

/// A Receipt the owner dismissed, as it is stored. `removed` says that the owner took that back. Released property
/// names and meanings must not change, because CloudKit only allows adding to them.
@Model
final class StoredDismissedReceipt: SyncedRecord {
    var mailbox = ""
    /// Gmail's message id in hexadecimal, as in `StoredScannedEmail`.
    var emailID = ""
    /// The id of the Finding, or empty for everything the email shows.
    var finding = ""
    var writer = ""
    var saved = Date.distantPast
    var removed = false

    init(_ receipt: DismissedReceipt) {
        mailbox = receipt.email.mailbox
        emailID = receipt.email.id.hex
        finding = receipt.findingID ?? ""
    }

    var key: DismissedReceipt? {
        GmailMessageID(hex: emailID).map {
            DismissedReceipt(EmailReference(mailbox, $0), findingID: finding.isEmpty ? nil : finding)
        }
    }
}

extension SwiftDataStorage {
    public func dismissedReceipts() throws -> [DismissedReceipt] {
        try current(StoredDismissedReceipt.self).compactMap(\.key)
    }

    public func dismiss(_ receipts: [DismissedReceipt]) throws { try save(receipts, areRestored: false) }

    public func restore(_ receipts: [DismissedReceipt]) throws { try save(receipts, areRestored: true) }

    private func save(_ receipts: [DismissedReceipt], areRestored: Bool) throws {
        try write {
            for receipt in receipts {
                let id = receipt.email.id.hex
                // The address may be written in another way.
                let records: [StoredDismissedReceipt] = try records(#Predicate { $0.emailID == id })
                    .filter { $0.key == receipt }
                try put(among: records, new: StoredDismissedReceipt(receipt)) { $0.removed = areRestored }
            }
        }
    }
}
