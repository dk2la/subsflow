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

    /// What the owner confirmed or filled in on one device counts, however another one reads the email. And if one device
    /// could read it, it needs no review because another one couldn't.
    var standing: Standing {
        guard !removed else { return .usual }
        guard let email, case .receipts = email.outcome else { return .givesWay }
        return email.isConfirmed ? .confirmed : .usual
    }
}

extension SwiftDataStorage {
    /// Leaves out records that can't be understood, so their emails are read again.
    public func scannedEmails() throws -> [ScannedEmail] {
        let records = try modelContext.fetch(FetchDescriptor<StoredScannedEmail>())
        return Dictionary(grouping: records, by: \.key).values.compactMap { readings in
            guard let current = readings.current, var email = current.email else { return nil }
            // Each device may have confirmed what it read, before it knew of the other.
            for other in readings.sorted(by: { $0.wins(over: $1) }) where other.standing == .confirmed && other !== current {
                if let other = other.email { email.add(confirmedIn: other) }
            }
            return email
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
