import Foundation
import SubsflowCore
import SwiftData

/// What a Scan learned from one email. No email text, because it syncs: only the extracted details, or the sender and
/// subject of a Receipt that couldn't be read, until the owner has dealt with it.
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

    /// The ids of the Findings in it that the owner confirmed, as JSON. Empty if there are none.
    var confirmed = Data()

    init(_ email: EmailReference) {
        mailbox = email.mailbox
        emailID = email.id.hex
    }

    var key: [String] { [GmailAddress.canonical(mailbox), emailID] }

    /// Nil if it can't be understood, such as one saved by a newer version of the app.
    var email: ScannedEmail? {
        guard let id = GmailMessageID(hex: emailID),
            let outcome = try? JSONDecoder().decode(ScannedEmail.Outcome.self, from: outcome)
        else { return nil }
        let confirmed = (try? JSONDecoder().decode(Set<Finding.ID>.self, from: confirmed)) ?? []
        return ScannedEmail(EmailReference(mailbox, id), outcome: outcome, confirmed: confirmed)
    }
}

extension SwiftDataStorage {
    /// Leaves out records that can't be understood, so their emails are read again.
    public func scannedEmails() throws -> [ScannedEmail] {
        let records = try modelContext.fetch(FetchDescriptor<StoredScannedEmail>()).filter { !$0.removed }
        let sources = try subscriptions().flatMap(\.sources) + usageBasedServices().compactMap(\.source)
        let tracked = Set(sources.map(\.findingID))
        return Dictionary(grouping: records, by: \.key).values.compactMap { readings in
            ScannedEmail.counting(readings.sorted { $0.wins(over: $1) }.compactMap(\.email), tracked: tracked)
        }
    }

    public func save(_ emails: [ScannedEmail]) throws {
        try write {
            for email in emails {
                let new = StoredScannedEmail(email.email)
                let (id, key) = (new.emailID, new.key)
                // The address may be written in another way.
                let records: [StoredScannedEmail] = try records(#Predicate { $0.emailID == id }).filter { $0.key == key }
                try put(among: records, new: new) {
                    $0.outcome = try JSONEncoder().encode(email.outcome)
                    $0.confirmed = email.confirmed.isEmpty ? Data() : try JSONEncoder().encode(email.confirmed.sorted())
                }
            }
        }
    }

    public func forgetSenders(of emails: Set<EmailReference>) throws {
        let writer = writer
        try write {
            for record in try records(#Predicate<StoredScannedEmail> { $0.writer == writer }) {
                guard let email = record.email, emails.contains(email.email), case .unreadable(let receipt) = email.outcome,
                    receipt != receipt.withoutSender
                else { continue }
                record.outcome = try JSONEncoder().encode(ScannedEmail.Outcome.unreadable(receipt.withoutSender))
            }
        }
    }
}
