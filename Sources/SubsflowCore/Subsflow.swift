import Foundation

/// The core of the app: all behaviour, behind one interface.
public struct Subsflow: Sendable {
    private let reader: any ReceiptReader
    private let storage: any Storage
    private let now: @Sendable () -> Date

    /// - Parameter now: the clock.
    public init(
        reader: any ReceiptReader, storage: any Storage, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.reader = reader
        self.storage = storage
        self.now = now
    }

    /// Searches a Mailbox for Receipts and records what they show.
    public func scan(_ mailbox: any Mailbox, _ range: ScanRange) async throws {
        for header in try await mailbox.headers(in: range.interval(now: now())) {
            guard let text = try await mailbox.text(of: header.id) else { continue }
            guard case .items(let items) = try await reader.read(Email(header: header, text: text)) else { continue }
            let receipts = items.map {
                Receipt(mailbox: mailbox.address, emailID: header.id, date: $0.date ?? header.date, item: $0)
            }
            try await storage.save(
                ScannedEmail(mailbox: mailbox.address, emailID: header.id, outcome: .receipts(receipts)))
        }
    }

    /// What the Receipts read so far point to.
    public func findings() async throws -> [Finding] {
        try await storage.scannedEmails().flatMap { email -> [Receipt] in
            guard case .receipts(let receipts) = email.outcome else { return [] }
            return receipts
        }.map { Finding(id: $0.item.service, receipts: [$0]) }
    }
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
