import Foundation

/// The core of the app: all behaviour, behind one interface.
public struct Subsflow: Sendable {
    let reader: any ReceiptReader
    let storage: any Storage
    let connector: any MailboxConnector
    let secrets: any SecretStorage
    let now: @Sendable () -> Date
    let timeZone: @Sendable () -> TimeZone

    /// - Parameters:
    ///   - connector: opens the Mailboxes the owner connects.
    ///   - secrets: keeps their passwords and keys.
    ///   - now: the clock.
    ///   - timeZone: where the owner is, which decides what day it is.
    public init(
        reader: any ReceiptReader, storage: any Storage, connector: any MailboxConnector = NoConnector(),
        secrets: any SecretStorage = InMemorySecrets(), now: @escaping @Sendable () -> Date = { Date() },
        timeZone: @escaping @Sendable () -> TimeZone = { .current }
    ) {
        self.reader = reader
        self.storage = storage
        self.connector = connector
        self.secrets = secrets
        self.now = now
        self.timeZone = timeZone
    }

    /// Searches a Mailbox for Receipts and records what they show. Only emails that look like Receipts reach
    /// the reader.
    ///
    /// Each email is recorded as soon as it is read, and a recorded email is never read again. Repeated,
    /// overlapping and interrupted Scans are therefore safe.
    @discardableResult
    public func scan(
        _ mailbox: any Mailbox, _ range: ScanRange, onProgress: @Sendable (ScanProgress) -> Void = { _ in }
    ) async throws -> ScanReport {
        try await reader.checkReady()
        let address = GmailAddress.trimmed(mailbox.address)
        let interval = range.interval(now: now())

        var seen = Set<GmailMessageID>()
        let headers = try await mailbox.headers(in: interval)
            .filter { interval.contains($0.date) && seen.insert($0.id).inserted }
            .sorted { $0.date > $1.date }
        let recorded = Set(try await storage.scannedEmails().filter { $0.mailbox == address }.map(\.emailID))

        var report = ScanReport(emails: headers.count)
        for (index, header) in headers.enumerated() {
            try Task.checkCancellation()
            onProgress(ScanProgress(done: index, total: headers.count))
            if recorded.contains(header.id) {
                report.alreadyScanned += 1
                continue
            }
            let verdict = ReceiptFilter.verdict(on: header)
            guard verdict != .other else {
                report.rejected.append(header)
                continue
            }
            guard let text = try await mailbox.text(of: header.id) else { continue }
            guard verdict == .receipt || ReceiptFilter.mentionsAmount(text) else {
                report.rejected.append(header)
                continue
            }

            let outcome: ScannedEmail.Outcome
            switch try await reader.read(Email(header: header, text: text)) {
            case .items(let items):
                let receipts = items.filter { $0.kind != .oneTime }.map {
                    Receipt(mailbox: address, emailID: header.id, date: $0.date ?? header.date, item: $0)
                }
                report.receipts += receipts
                report.oneTimePayments += items.count - receipts.count
                if items.isEmpty { report.notReceipts.append(header) }
                outcome = .receipts(receipts)
            case .couldNotRead(let reason):
                let unreadable = UnreadableReceipt(
                    mailbox: address, emailID: header.id, date: header.date, sender: header.sender,
                    subject: header.subject, reason: reason)
                report.unreadable.append(unreadable)
                outcome = .unreadable(unreadable)
            }
            try await storage.save(ScannedEmail(mailbox: address, emailID: header.id, outcome: outcome))
        }
        onProgress(ScanProgress(done: headers.count, total: headers.count))
        return report
    }

    /// What the Receipts read so far point to, by service name. The same service in two Mailboxes is two
    /// Findings, and so are a Subscription and a Usage-based Service from one company. Confirmed and
    /// dismissed ones are left out.
    public func findings() async throws -> [Finding] {
        let receipts = try await undismissedEmails().flatMap { email -> [Receipt] in
            guard case .receipts(let receipts) = email.outcome else { return [] }
            return receipts
        }
        let confirmed = Set(
            try await storage.subscriptions().compactMap(\.source?.findingID)
                + storage.usageBasedServices().compactMap(\.source?.findingID))
        return Dictionary(grouping: receipts.filter { !confirmed.contains($0.findingID) }, by: \.findingID)
            .map { Finding(id: $0, receipts: $1.sorted { ($0.date, $0.emailID.value) > ($1.date, $1.emailID.value) }) }
            .sorted { $0.id < $1.id }
    }

    /// Emails that look like Receipts but couldn't be read, newest first. Dismissed ones are left out.
    public func unreadableReceipts() async throws -> [UnreadableReceipt] {
        try await undismissedEmails().compactMap { email -> UnreadableReceipt? in
            guard case .unreadable(let receipt) = email.outcome else { return nil }
            return receipt
        }.sorted { ($0.date, $0.emailID.value) > ($1.date, $1.emailID.value) }
    }
}

/// What one Scan did. It is not stored: it lasts only as long as the caller keeps it.
public struct ScanReport: Sendable {
    /// Emails in the time range.
    public var emails: Int
    /// Emails an earlier Scan had already read.
    public var alreadyScanned = 0
    /// Emails that don't look like Receipts, so no reader saw them.
    public var rejected: [EmailHeader] = []
    /// Emails the reader found not to be Receipts.
    public var notReceipts: [EmailHeader] = []
    /// One-time payments, which are ignored.
    public var oneTimePayments = 0
    /// Newly read Receipts for something ongoing, one per item.
    public var receipts: [Receipt] = []
    /// Newly found Receipts that couldn't be read.
    public var unreadable: [UnreadableReceipt] = []
}

public struct ScanProgress: Hashable, Sendable {
    /// Emails dealt with so far.
    public var done: Int
    public var total: Int
}

/// The time range of a Scan.
public enum ScanRange: Hashable, Sendable {
    /// From this many days ago until now.
    case last(days: Int)
    case between(DateInterval)

    func interval(now: Date) -> DateInterval {
        switch self {
        case .last(let days): DateInterval(start: now.addingTimeInterval(-Double(max(days, 0)) * 86_400), end: now)
        case .between(let interval): interval
        }
    }
}
