import Foundation
import SubsflowCore
import Testing

/// The Receipt filter, seen through a Scan.
@Suite struct FilterTests {
    private func scan(_ message: FakeMailbox.Message) async throws -> (report: ScanReport, read: Bool, opened: Bool) {
        let reader = FakeReader(.items([.streamly()]))
        let mailbox = FakeMailbox([message])
        let report = try await makeCore(reader).scan(mailbox, .last(days: 30))
        return (report, !reader.seenIDs.isEmpty, !mailbox.openedIDs.isEmpty)
    }

    @Test(arguments: [
        "Your receipt from Streamly", "Invoice #1042", "Payment confirmation", "Your subscription will renew soon",
        "Your free trial has started", "Квитанция об оплате", "Ваша подписка продлена", "ใบเสร็จรับเงินของคุณ",
        "Ihre Rechnung für Dezember", "Votre reçu", "Tu suscripción se ha renovado",
    ])
    func aReceiptSubjectReachesTheReader(subject: String) async throws {
        let result = try await scan(message(1, from: "Streamly <hello@streamly.example>", subject, text: ""))
        #expect(result.read)
        #expect(result.report.rejected.isEmpty)
    }

    @Test(arguments: [
        "Lunch on Friday?", "About the billionaire documentary", "Your weekly digest", "Привет, как дела?", "",
    ])
    func otherEmailIsRejectedWithoutDownloadingIt(subject: String) async throws {
        let result = try await scan(message(1, from: "Sam <sam@friends.example>", subject, text: "It was €9.99"))
        #expect(!result.read)
        #expect(!result.opened)
        #expect(result.report.rejected.map(\.subject) == [subject])
    }

    @Test func aBillingSenderIsEnough() async throws {
        let result = try await scan(message(1, from: "Streamly <invoice+statements@pay.example>", "Streamly #1042"))
        #expect(result.read)
    }

    @Test(arguments: [
        "You will pay €9.99 a month", "Total: 1 299,00 ₽", "Total USD 12.00", "12.00 USD charged", "฿259 per month",
        "Rp 54.990", "R$ 21,90",
    ])
    func aVagueSubjectNeedsAnAmountInTheText(text: String) async throws {
        let result = try await scan(message(1, from: "Streamly <hi@streamly.example>", "Welcome to Premium", text: text))
        #expect(result.read)
    }

    @Test func aVagueSubjectWithoutAnAmountIsRejected() async throws {
        let result = try await scan(
            message(1, from: "Streamly <hi@streamly.example>", "Welcome to Premium", text: "Try our 3 new features."))
        #expect(!result.read)
        #expect(result.report.rejected.count == 1)
    }

    @Test func rejectedEmailIsNotAFindingOrForReview() async throws {
        let core = makeCore(FakeReader(.couldNotRead(reason: "Unclear.")))
        try await core.scan(FakeMailbox([message(1, from: "Sam <sam@friends.example>", "Lunch?")]), .last(days: 30))
        #expect(try await core.findings().isEmpty)
        #expect(try await core.unreadableReceipts().isEmpty)
    }
}
