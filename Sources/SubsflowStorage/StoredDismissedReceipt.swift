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
        mailbox = receipt.mailbox
        emailID = receipt.emailID.hex
        finding = receipt.findingID ?? ""
    }

    var key: [String] { [mailbox, emailID, finding] }
}

extension SwiftDataStorage {
    public func dismissedReceipts() throws -> [DismissedReceipt] {
        try current(StoredDismissedReceipt.self).compactMap { record in
            GmailMessageID(hex: record.emailID).map {
                DismissedReceipt(
                    mailbox: record.mailbox, emailID: $0, findingID: record.finding.isEmpty ? nil : record.finding)
            }
        }
    }

    public func dismiss(_ receipts: [DismissedReceipt]) throws { try save(receipts, areRestored: false) }

    public func restore(_ receipts: [DismissedReceipt]) throws { try save(receipts, areRestored: true) }

    private func save(_ receipts: [DismissedReceipt], areRestored: Bool) throws {
        try write {
            for receipt in receipts {
                let (mailbox, emailID, finding) = (receipt.mailbox, receipt.emailID.hex, receipt.findingID ?? "")
                let records: [StoredDismissedReceipt] = try records(
                    #Predicate { $0.mailbox == mailbox && $0.emailID == emailID && $0.finding == finding })
                try put(among: records, new: StoredDismissedReceipt(receipt)) { $0.removed = areRestored }
            }
        }
    }
}
