import Foundation

/// The core of the app: all behaviour, behind one interface.
public struct Subsflow: Sendable {
    let reader: any ReceiptReader
    let storage: any Storage
    let connector: any MailboxConnector
    let secrets: any SecretStorage
    let openRouter: any OpenRouterService
    let readingSettingsStorage: any ReadingSettingsStorage
    let now: @Sendable () -> Date
    let timeZone: @Sendable () -> TimeZone
    let history = UndoHistory()
    let scanActivity = ScanActivity()

    /// - Parameters:
    ///   - reader: reads Receipts, unless the owner chooses OpenRouter.
    ///   - connector: opens the Mailboxes the owner connects.
    ///   - secrets: keeps their passwords and keys.
    ///   - openRouter: used only as far as the owner allows.
    ///   - readingSettings: keeps what the owner chose on this device.
    ///   - now: the clock.
    ///   - timeZone: where the owner is, which decides what day it is.
    public init(
        reader: any ReceiptReader, storage: any Storage, connector: any MailboxConnector = NoConnector(),
        secrets: any SecretStorage = InMemorySecrets(), openRouter: any OpenRouterService = NoOpenRouter(),
        readingSettings: any ReadingSettingsStorage = InMemoryReadingSettings(),
        now: @escaping @Sendable () -> Date = { Date() },
        timeZone: @escaping @Sendable () -> TimeZone = { .current }
    ) {
        self.reader = reader
        self.storage = storage
        self.connector = connector
        self.secrets = secrets
        self.openRouter = openRouter
        readingSettingsStorage = readingSettings
        self.now = now
        self.timeZone = timeZone
    }

    /// Searches a Mailbox for Receipts and records what they show. Only emails that look like Receipts reach
    /// the reader.
    ///
    /// Each email is recorded as soon as it is read, and a recorded email is never read again. Repeated,
    /// overlapping and interrupted Scans are therefore safe.
    ///
    /// - Parameter isAutomatic: whether the owner didn't ask for it. Emails at which the reader fails are then left for a
    ///   later Scan, and this one throws once it has read the others.
    @discardableResult
    public func scan(
        _ mailbox: any Mailbox, _ range: ScanRange, isAutomatic: Bool = false,
        onProgress: @Sendable (ScanProgress) -> Void = { _ in }
    ) async throws -> ScanReport {
        var reading = EmailReading(self, isAutomatic: isAutomatic)
        try await reading.checkReady()
        let address = GmailAddress.trimmed(mailbox.address)
        let interval = range.interval(now: now())

        var seen = Set<GmailMessageID>()
        let headers = try await mailbox.headers(in: interval)
            .filter { interval.contains($0.date) && seen.insert($0.id).inserted }
            .sorted { $0.date > $1.date }
        let recorded = Set(try await storage.scannedEmails().filter { $0.mailbox == address }.map(\.emailID))

        var report = ScanReport(emails: headers.count)
        var leftForLater: String?
        for (index, header) in headers.enumerated() {
            try Task.checkCancellation()
            onProgress(ScanProgress(done: index, total: headers.count))
            if recorded.contains(header.id) {
                report.alreadyScanned += 1
                continue
            }
            guard ReceiptFilter.verdict(on: header) != .other else {
                report.rejected.append(header)
                continue
            }
            guard let text = try await mailbox.text(of: header.id) else { continue }
            guard let email = LikelyReceipt(header, text: text) else {
                report.rejected.append(header)
                continue
            }

            let result = try await reading.read(email)
            if case .readerFailed(let reason) = result, isAutomatic {
                leftForLater = reason
                continue
            }
            let scanned = ScannedEmail(result, of: header, in: address)
            if case .items(let items) = result {
                report.oneTimePayments += items.count { $0.kind == .oneTime }
                if items.isEmpty { report.notReceipts.append(header) }
            }
            switch scanned.outcome {
            case .receipts(let receipts): report.receipts += receipts
            case .unreadable(let receipt): report.unreadable.append(receipt)
            }
            try await storage.save(scanned)
        }
        onProgress(ScanProgress(done: headers.count, total: headers.count))
        // The Scan must not count as successful, or the next one might not reach these emails.
        if let leftForLater {
            throw ReceiptReaderError.notReady("Some Receipts couldn't be read for now. \(leftForLater)")
        }
        return report
    }

    /// What the Receipts read so far point to, by service name. The same service in two Mailboxes is two
    /// Findings, and so are a Subscription and a Usage-based Service from one company. Confirmed and
    /// dismissed ones are left out.
    public func findings() async throws -> [Finding] {
        let sources = try await storage.subscriptions().flatMap(\.sources)
            + storage.usageBasedServices().flatMap(\.sources)
        let confirmed = Set(sources.map(\.findingID))
        return try await receiptsByFinding().filter { !confirmed.contains($0.key) }
            .map { Finding(id: $0, receipts: $1) }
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
