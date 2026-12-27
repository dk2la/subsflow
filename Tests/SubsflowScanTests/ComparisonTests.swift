import Foundation
import SubsflowCore
import Synchronization
import Testing

@testable import subsflow_scan

/// The comparison the owner reads, made by one Scan of a made-up Mailbox.
@Suite struct ComparisonTests {
    private let streamly = ReceiptItem(
        service: "Streamly", kind: .subscription, price: Money(9.99, "EUR"), renewal: RenewalInterval(1, .month))

    @Test func bothReadersGetTheSameReceiptsFromOneScan() async throws {
        let onDevice = FakeReader(.items([streamly]))
        let openRouter = FakeReader(.items([streamly]))
        let mailbox = FakeMailbox([email(1, "Your receipt"), email(2, from: "Sam <sam@friends.example>", "Lunch?")])

        let text = try await compare(onDevice, openRouter, mailbox)

        #expect(onDevice.seen == ["Your receipt"])
        #expect(openRouter.seen == ["Your receipt"])
        #expect(mailbox.opened == 1, "The Receipt is downloaded once")
        #expect(text.contains("Same: 1"))
        #expect(text.contains("Different: 0"))
        #expect(text.contains("https://mail.google.com/mail/?authuser=owner@example.com#all/1"))
    }

    @Test func aDifferenceIsNamedAndBothResultsAreShown() async throws {
        var other = streamly
        other.price = Money(12, "USD")
        other.renewal = RenewalInterval(1, .year)

        let text = try await compare(FakeReader(.items([streamly])), FakeReader(.items([other])), one)

        #expect(text.contains("Different: 1"))
        #expect(text.contains("Differs in: price, renewal"))
        #expect(line(of: "On-device", in: text)?.contains("9.99 EUR") == true)
        #expect(line(of: "OpenRouter", in: text)?.contains("12 USD") == true)
    }

    @Test(arguments: [
        ("kind", ReceiptItem(service: "Streamly", kind: .usageBased)),
        ("Trial", ReceiptItem(service: "Streamly", kind: .subscription, isTrial: true)),
        ("service", ReceiptItem(service: "Cloudy", kind: .subscription)),
        ("date", ReceiptItem(service: "Streamly", kind: .subscription, date: Date(timeIntervalSince1970: 1_797_000_000))),
    ])
    func everyDetailIsCompared(name: String, other: ReceiptItem) async throws {
        let plain = ReceiptItem(service: "Streamly", kind: .subscription)
        let text = try await compare(FakeReader(.items([plain])), FakeReader(.items([other])), one)
        #expect(text.contains("Differs in: \(name)\n"))
    }

    @Test func spellingAndOrderAreNotDifferences() async throws {
        let cloudy = ReceiptItem(service: "Cloudy", kind: .usageBased)
        var spelled = streamly
        spelled.service = "STREAMLY, Inc."
        let text = try await compare(
            FakeReader(.items([streamly, cloudy])), FakeReader(.items([cloudy, spelled])), one)
        #expect(text.contains("Same: 1"))
    }

    @Test func anItemOnlyOneReaderFoundIsADifference() async throws {
        let cloudy = ReceiptItem(service: "Cloudy", kind: .usageBased)
        let extra = try await compare(FakeReader(.items([streamly])), FakeReader(.items([cloudy, streamly])), one)
        #expect(extra.contains("Differs in: number of items"))

        let none = try await compare(FakeReader(.items([streamly])), FakeReader(.items([])), one)
        #expect(none.contains("Differs in: whether it is a Receipt"))
        #expect(line(of: "OpenRouter", in: none)?.contains("not a Receipt") == true)
    }

    @Test func unreadableReceiptsAreListedWithTheOtherResult() async throws {
        let text = try await compare(
            FakeReader(.couldNotRead(reason: "Thai isn't supported.")), FakeReader(.items([streamly])), one)
        #expect(text.contains("Not read by at least one: 1"))
        #expect(line(of: "On-device", in: text)?.contains("COULD NOT READ: Thai isn't supported.") == true)
        #expect(line(of: "OpenRouter", in: text)?.contains("9.99 EUR") == true)
    }

    @Test func rejectedEmailsAreListedBySenderAndSubject() async throws {
        let mailbox = FakeMailbox([email(2, from: "Gym <hello@gym.example>", "See you next month", "PRIVATE text")])
        let text = try await compare(FakeReader(.items([])), FakeReader(.items([])), mailbox)
        #expect(text.contains("Rejected by the filter: 1"))
        #expect(text.contains("Gym <hello@gym.example>: See you next month"))
        #expect(!text.contains("PRIVATE"))
    }

    @Test func theComparisonHoldsNoEmailText() async throws {
        let mailbox = FakeMailbox([email(1, "Your receipt", "PRIVATE text\u{1B}[2J")])
        // A model could copy the email into a name.
        let copied = ReceiptItem(service: "Streamly\u{1B}[2J " + String(repeating: "x", count: 500), kind: .oneTime)
        let text = try await compare(FakeReader(.items([copied])), FakeReader(.items([streamly])), mailbox)
        #expect(!text.contains("PRIVATE"))
        #expect(!text.contains("\u{1B}"))
        #expect(!text.contains(String(repeating: "x", count: 100)))
    }

    // MARK: A reader that can't be used

    @Test func aReaderThatIsNotReadyIsAnnouncedAndTheOtherStillRuns() async throws {
        let onDevice = FakeReader(.items([]), notReady: "Apple Intelligence is off.")
        let openRouter = FakeReader(.items([streamly]))
        let text = try await compare(onDevice, openRouter, one)

        #expect(text.hasPrefix("WARNING: On-device was not ready, so there is nothing to compare: Apple Intelligence is off.\n"))
        #expect(onDevice.seen.isEmpty)
        #expect(line(of: "OpenRouter", in: text)?.contains("Streamly") == true)
        #expect(!text.contains("Different: 1"))
    }

    @Test func theScanDoesNotStartWhenNeitherIsReady() async throws {
        let mailbox = one
        let error = await #expect(throws: ReceiptReaderError.self) {
            try await compare(
                FakeReader(.items([]), notReady: "Turn it on."), FakeReader(.items([]), notReady: "Check the key."), mailbox)
        }
        #expect(error?.localizedDescription == "On-device: Turn it on. OpenRouter: Check the key.")
        #expect(mailbox.opened == 0)
    }

    @Test func aReaderThatKeepsFailingIsLeftOutButTheScanGoesOn() async throws {
        let onDevice = FakeReader(.items([streamly]))
        let openRouter = FakeReader(.items([streamly]), failsFromCall: 2)
        let mailbox = FakeMailbox((1...6).map { email($0, "Receipt \($0)") })
        let text = try await compare(onDevice, openRouter, mailbox)

        #expect(onDevice.seen.count == 6)
        #expect(openRouter.seen.count == 4, "It gets three chances in a row")
        #expect(text.contains("WARNING: OpenRouter stopped working during the Scan: No credits left."))
        #expect(text.contains("Same: 1"))
        #expect(text.contains("Not read by at least one: 5"))
    }

    @Test func theScanStopsWhenBothKeepFailing() async throws {
        let mailbox = FakeMailbox((1...6).map { email($0, "Receipt \($0)") })
        await #expect(throws: ReceiptReaderError.self) {
            try await compare(
                FakeReader(.items([streamly]), failsFromCall: 1), FakeReader(.items([streamly]), failsFromCall: 1), mailbox)
        }
        #expect(mailbox.opened == 3)
    }

    // MARK: Helpers

    private var one: FakeMailbox { FakeMailbox([email(1, "Your receipt")]) }

    private func compare(_ onDevice: FakeReader, _ openRouter: FakeReader, _ mailbox: FakeMailbox) async throws -> String {
        let reader = ComparingReader(("On-device", onDevice), ("OpenRouter", openRouter))
        let report = try await Subsflow(reader: reader, storage: InMemoryStorage()).scan(mailbox, .last(days: 30))
        return await reader.comparison.text(mailbox: mailbox.address, rejected: report.rejected)
    }

    private func line(of reader: String, in text: String) -> String? {
        text.split(separator: "\n").first { $0.hasPrefix("    \(reader)") }.map(String.init)
    }
}

private func email(
    _ id: UInt64, from sender: String = "Streamly <billing@streamly.example>", _ subject: String, _ text: String = "€9.99"
) -> Email {
    Email(
        header: EmailHeader(
            id: GmailMessageID(id), sender: sender, subject: subject, date: Date().addingTimeInterval(-Double(id) * 3600)),
        text: text)
}

private final class FakeMailbox: Mailbox {
    let address = "owner@example.com"
    private let emails: [Email]
    private let count = Mutex(0)

    init(_ emails: [Email]) { self.emails = emails }

    var opened: Int { count.withLock { $0 } }

    func headers(in range: DateInterval) async throws -> [EmailHeader] { emails.map(\.header) }

    func text(of id: GmailMessageID) async throws -> String? {
        count.withLock { $0 += 1 }
        return emails.first { $0.header.id == id }?.text
    }
}

private final class FakeReader: ReceiptReader {
    private let answer: ReadingResult
    private let notReady: String?
    private let failsFromCall: Int
    private let subjects = Mutex<[String]>([])

    init(_ answer: ReadingResult, notReady: String? = nil, failsFromCall: Int = .max) {
        self.answer = answer
        self.notReady = notReady
        self.failsFromCall = failsFromCall
    }

    var seen: [String] { subjects.withLock { $0 } }

    func checkReady() async throws { if let notReady { throw ReceiptReaderError.notReady(notReady) } }

    func read(_ email: Email) async throws -> ReadingResult {
        let calls = subjects.withLock { $0.append(email.header.subject); return $0.count }
        if calls >= failsFromCall { throw ReceiptReaderError.notReady("No credits left.") }
        return answer
    }
}
