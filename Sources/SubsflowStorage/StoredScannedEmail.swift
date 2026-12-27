import Foundation
import SubsflowCore
import SwiftData

/// What a Scan learned from one email. No email text.
@Model
final class StoredScannedEmail {
    var mailbox = ""
    /// Gmail's message id in hexadecimal. The database has no unsigned 64-bit numbers.
    var emailID = ""
    var saved = Date.distantPast
    /// A `ScannedEmail.Outcome` as JSON.
    var outcome = Data()

    init(mailbox: String, emailID: String) {
        self.mailbox = mailbox
        self.emailID = emailID
    }
}

extension SwiftDataStorage {
    /// Leaves out records that can't be understood, so their emails are read again.
    public func scannedEmails() throws -> [ScannedEmail] {
        let newestFirst = FetchDescriptor<StoredScannedEmail>(sortBy: [SortDescriptor(\.saved, order: .reverse)])
        let decoder = JSONDecoder()
        var seen = Set<[String]>()
        return try modelContext.fetch(newestFirst).compactMap { record -> ScannedEmail? in
            guard seen.insert([record.mailbox, record.emailID]).inserted, let id = GmailMessageID(hex: record.emailID),
                let outcome = try? decoder.decode(ScannedEmail.Outcome.self, from: record.outcome)
            else { return nil }
            return ScannedEmail(mailbox: record.mailbox, emailID: id, outcome: outcome)
        }
    }

    public func save(_ email: ScannedEmail) throws {
        let (mailbox, emailID) = (email.mailbox, email.emailID.hex)
        let outcome = try JSONEncoder().encode(email.outcome)
        try write {
            let records = try modelContext.fetch(
                FetchDescriptor<StoredScannedEmail>(
                    predicate: #Predicate { $0.mailbox == mailbox && $0.emailID == emailID }))
            let record = records.first ?? StoredScannedEmail(mailbox: mailbox, emailID: emailID)
            if records.isEmpty { modelContext.insert(record) }
            record.saved = Date()
            record.outcome = outcome
            records.dropFirst().forEach(modelContext.delete)
        }
    }
}
