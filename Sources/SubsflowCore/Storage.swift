import Foundation

/// Everything the core keeps. Each concern has its own protocol.
public protocol Storage: ScannedEmailStorage, SubscriptionStorage, ChargeStorage, UsageBasedServiceStorage,
    MailboxStorage, NoticeStorage, DismissalStorage
{}

/// Where the core keeps what it learned from emails.
public protocol ScannedEmailStorage: Sendable {
    func scannedEmails() async throws -> [ScannedEmail]

    /// Saves what was learned from some emails, replacing anything earlier about them. Saves all of them, or none if it
    /// fails.
    func save(_ emails: [ScannedEmail]) async throws

    /// Deletes the sender and subject of those that couldn't be read, as far as this device saved them. It doesn't make
    /// what this device saved the latest.
    func forgetSenders(of emails: Set<EmailReference>) async throws
}

/// What remains of an email once it has been read. Holds no email text.
public struct ScannedEmail: Hashable, Sendable, Codable {
    public enum Outcome: Hashable, Sendable, Codable {
        /// Empty if the email showed nothing ongoing, such as a one-time payment. It is still recorded, so
        /// the next Scan doesn't read it again.
        case receipts([Receipt])
        case unreadable(UnreadableReceipt)
    }

    public var email: EmailReference
    public var outcome: Outcome
    /// The Findings that the owner confirmed as they were read here. Another device may read the email differently, and
    /// then this reading counts, whichever is the latest.
    public var confirmed: Set<Finding.ID>

    public init(_ email: EmailReference, outcome: Outcome, confirmed: Set<Finding.ID> = []) {
        self.email = email
        self.outcome = outcome
        self.confirmed = confirmed
    }

    public init(mailbox: String, emailID: GmailMessageID, outcome: Outcome) {
        self.init(EmailReference(mailbox, emailID), outcome: outcome)
    }
}

extension ScannedEmail {
    /// The ones for something ongoing. Empty if it couldn't be read.
    var receipts: [Receipt] {
        guard case .receipts(let receipts) = outcome else { return [] }
        return receipts
    }

    /// What counts if several devices read one email. That is what the owner confirmed or filled in, and all of it if they
    /// did so on each device. Otherwise it is the reading with the most Receipts for something tracked, then one that
    /// could be read, and then the latest.
    /// - Parameters:
    ///   - readings: the latest first.
    ///   - tracked: the Findings whose Receipts are for something tracked.
    public static func counting(_ readings: [ScannedEmail], tracked: Set<Finding.ID>) -> ScannedEmail? {
        let confirmed = readings.filter(\.isConfirmed)
        if var email = confirmed.first {
            for other in confirmed.dropFirst() { email.add(confirmedIn: other) }
            return email
        }
        func rank(_ email: ScannedEmail) -> Int {
            guard case .receipts(let receipts) = email.outcome else { return -1 }
            return tracked.intersection(receipts.map(\.findingID)).count
        }
        let best = readings.map(rank).max()
        return readings.first { rank($0) == best }
    }

    /// Whether the owner confirmed what was read, or filled it in.
    private var isConfirmed: Bool { !confirmed.isEmpty || receipts.contains { $0.filledIn == true } }

    /// Adds what the owner confirmed in another reading of the same email. The rest of that reading doesn't count.
    private mutating func add(confirmedIn other: ScannedEmail) {
        guard case .receipts(let receipts) = outcome else { return }
        let known = Set(receipts.map(\.findingID))
        let added = other.receipts.filter {
            (other.confirmed.contains($0.findingID) || $0.filledIn == true) && !known.contains($0.findingID)
        }
        outcome = .receipts(receipts + added)
        confirmed.formUnion(other.confirmed)
    }
}

extension ScannedEmailStorage {
    public func save(_ email: ScannedEmail) async throws { try await save([email]) }
}
