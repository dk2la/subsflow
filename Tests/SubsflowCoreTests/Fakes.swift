import Foundation
import Synchronization
import SubsflowCore

let now = Date(timeIntervalSince1970: 1_798_286_400)  // 26 December 2026, 12:00 UTC

func daysAgo(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

/// A made-up Mailbox held in memory.
final class FakeMailbox: Mailbox {
    struct Message {
        var header: EmailHeader
        var text: String?
    }

    let address: String
    private let messages: [Message]
    private let problem: MailboxError?
    private let opened = Mutex<[GmailMessageID]>([])
    private let onOpen: @Sendable (GmailMessageID) -> Void

    init(
        _ messages: [Message], address: String = "owner@example.com", problem: MailboxError? = nil,
        onOpen: @escaping @Sendable (GmailMessageID) -> Void = { _ in }
    ) {
        self.onOpen = onOpen
        self.address = address
        self.problem = problem
        self.messages = messages
    }

    /// The emails whose text was downloaded.
    var openedIDs: [GmailMessageID] { opened.withLock { $0 } }

    func headers(in range: DateInterval) async throws -> [EmailHeader] {
        if let problem { throw problem }
        return messages.map(\.header)
    }

    func text(of id: GmailMessageID) async throws -> String? {
        opened.withLock { $0.append(id) }
        onOpen(id)
        return messages.first { $0.header.id == id }?.text
    }
}

func message(
    _ id: UInt64, from sender: String = "Streamly <billing@streamly.example>",
    _ subject: String = "Your receipt from Streamly", text: String? = "You paid €9.99", daysAgo days: Double = 1
) -> FakeMailbox.Message {
    .init(header: EmailHeader(id: GmailMessageID(id), sender: sender, subject: subject, date: daysAgo(days)), text: text)
}

/// Answers by subject and remembers every email it was shown.
final class FakeReader: ReceiptReader {
    private let answers: [String: ReadingResult]
    private let fallback: ReadingResult
    private let notReady: ReceiptReaderError?
    private let failOnCall: Int?
    private let seen = Mutex<[Email]>([])
    private let interruption = Mutex<@Sendable () async throws -> Void>({})

    init(
        _ fallback: ReadingResult = .items([]), bySubject answers: [String: ReadingResult] = [:],
        notReady: ReceiptReaderError? = nil, failOnCall: Int? = nil
    ) {
        self.fallback = fallback
        self.answers = answers
        self.notReady = notReady
        self.failOnCall = failOnCall
    }

    var seenIDs: [GmailMessageID] { seen.withLock { $0.map(\.header.id) } }
    var seenTexts: [String] { seen.withLock { $0.map(\.text) } }

    /// Runs something while an email is being read.
    func beforeAnswering(_ interruption: @escaping @Sendable () async throws -> Void) {
        self.interruption.withLock { $0 = interruption }
    }

    func checkReady() async throws { if let notReady { throw notReady } }

    func read(_ email: Email) async throws -> ReadingResult {
        let calls = seen.withLock { $0.append(email); return $0.count }
        try await interruption.withLock { $0 }()
        if calls == failOnCall { throw ReceiptReaderError.notReady("Stopped half-way.") }
        return answers[email.header.subject] ?? fallback
    }
}

extension ReceiptItem {
    static func streamly(price: Decimal = 9.99, isTrial: Bool = false) -> ReceiptItem {
        ReceiptItem(
            service: "Streamly", kind: .subscription, price: Money(price, "EUR"),
            renewal: RenewalInterval(1, .month), isTrial: isTrial)
    }
}

func makeCore(_ reader: FakeReader, storage: InMemoryStorage = InMemoryStorage()) -> Subsflow {
    Subsflow(reader: reader, storage: storage, now: { now })
}
