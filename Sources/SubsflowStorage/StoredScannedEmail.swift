import Foundation
import SubsflowCore
import SwiftData

/// What a Scan learned from one email. No email text, because it syncs: only the extracted details, or the sender and
/// subject of a Receipt that couldn't be read.
@Model
final class StoredScannedEmail: SyncedRecord {
    var mailbox = ""
    /// Gmail's message id in hexadecimal. The database has no unsigned 64-bit numbers.
    var emailID = ""
    var writer = ""
    var saved = Date.distantPast
    var removed = false
    /// A `ScannedEmail.Outcome` as JSON.
    var outcome = Data()

    init(mailbox: String, emailID: String) {
        self.mailbox = mailbox
        self.emailID = emailID
    }

    var key: [String] { [mailbox, emailID] }

    /// Nil if it can't be understood, such as one saved by a newer version of the app.
    var decodedOutcome: ScannedEmail.Outcome? {
        try? JSONDecoder().decode(ScannedEmail.Outcome.self, from: outcome)
    }

    /// If one device could read the email, it needs no review because another one couldn't.
    var givesWay: Bool {
        guard case .receipts = decodedOutcome else { return !removed }
        return false
    }
}

extension SwiftDataStorage {
    /// Leaves out records that can't be understood, so their emails are read again.
    public func scannedEmails() throws -> [ScannedEmail] {
        try current(StoredScannedEmail.self).compactMap { record in
            guard let id = GmailMessageID(hex: record.emailID), let outcome = record.decodedOutcome else { return nil }
            return ScannedEmail(mailbox: record.mailbox, emailID: id, outcome: outcome)
        }
    }

    public func save(_ email: ScannedEmail) throws {
        let (mailbox, emailID) = (email.mailbox, email.emailID.hex)
        let outcome = try JSONEncoder().encode(email.outcome)
        try write {
            let records: [StoredScannedEmail] = try records(
                #Predicate { $0.mailbox == mailbox && $0.emailID == emailID })
            try put(among: records, new: StoredScannedEmail(mailbox: mailbox, emailID: emailID)) {
                $0.outcome = outcome
            }
        }
    }
}
