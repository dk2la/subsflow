import Foundation
import SubsflowCore
import Testing

@testable import SubsflowAdapters

@Suite struct ComposioMailboxTests {
    private func mailbox(_ composio: FakeComposio, address: String = "owner@example.com") -> ComposioMailbox {
        ComposioMailbox(address: address, accountID: "ca_1", client: composio.client())
    }

    private func date(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

    private var range: DateInterval {
        DateInterval(start: date("2026-11-30T10:00:00Z"), end: date("2026-12-26T12:00:00Z"))
    }

    private let receipt = FakeComposio.Message(
        id: "11be0ff83b7a1c11", internalDate: "1796092200000",
        headers: [
            ("Received", "by mail.example"), ("From", "Streämly <billing@streamly.example>"),
            ("SUBJECT", "=?utf-8?B?0KfQtdC6?="),
        ],
        source: "Content-Type: text/plain; charset=utf-8\r\n\r\nYou paid €9.99 ~~~???>>>\r\n")

    @Test func headersCarryTheGmailMessageID() async throws {
        let composio = FakeComposio {
            $0.messages = [
                receipt, .init(id: "ffffffffffffffff", internalDate: "1796169600500", headers: []),
                .init(id: "18c", internalDate: "1796169600000", headers: [("Subject", "Hello")]),
            ]
        }

        let headers = try await mailbox(composio).headers(in: range).sorted { $0.id.value > $1.id.value }

        #expect(
            headers == [
                EmailHeader(id: GmailMessageID(.max), sender: "", subject: "", date: date("2026-12-02T00:00:00Z") + 0.5),
                EmailHeader(
                    id: GmailMessageID(0x11be_0ff8_3b7a_1c11), sender: "Streämly <billing@streamly.example>",
                    subject: "Чек", date: date("2026-12-01T02:30:00Z")),
                EmailHeader(id: GmailMessageID(0x18c), sender: "", subject: "Hello", date: date("2026-12-02T00:00:00Z")),
            ])
        // Google reads these as seconds since 1970, without a time zone.
        let search = composio.requests.first { $0.name == "Gmail messages" }?.query["q"]
        #expect(search == "after:1796032740 before:1798286460")
    }

    @Test func textIsReadFromTheEmailSource() async throws {
        let composio = FakeComposio { $0.messages = [receipt] }
        let mailbox = mailbox(composio)

        #expect(try await mailbox.text(of: GmailMessageID(0x11be_0ff8_3b7a_1c11)) == "You paid €9.99 ~~~???>>>")
        #expect(try await mailbox.text(of: GmailMessageID(0x43)) == nil, "The email no longer exists")
    }

    @Test func aLongEmailIsCutOffAtTheSamePlaceAsOverIMAP() async throws {
        let start = "Content-Type: text/plain\r\n\r\n"
        var long = receipt
        long.source = start + String(repeating: "a", count: 1_500_000)
        let composio = FakeComposio { $0.messages = [long] }

        let text = try await mailbox(composio).text(of: GmailMessageID(0x11be_0ff8_3b7a_1c11))

        #expect(text?.count == 1_000_000 - start.utf8.count)
    }

    // MARK: The right Mailbox

    @Test(arguments: ["Made.Up.Name.Longer.Than.Google.Allows@Gmail.com", "madeupnamelongerthangoogleallows@googlemail.com"])
    func theAddressMayBeWrittenDifferently(address: String) async throws {
        let composio = FakeComposio { $0.addresses["ca_1"] = "madeupnamelongerthangoogleallows@gmail.com" }
        #expect(try await mailbox(composio, address: address).headers(in: range).isEmpty)
    }

    @Test func anotherMailboxIsNeverRead() async throws {
        let composio = FakeComposio {
            $0.addresses["ca_1"] = "someone.else@example.com"
            $0.messages = [receipt]
        }
        let mailbox = mailbox(composio)

        for _ in 1...2 {
            let message = try await refusal { try await mailbox.headers(in: range) }
            #expect(message.contains("someone.else@example.com") && message.contains("owner@example.com"))
        }
        _ = try await refusal { try await mailbox.text(of: GmailMessageID(0x18c)) }
        #expect(Set(composio.requests.map(\.name)) == ["Gmail profile"])
    }

    // MARK: Refusals

    @Test func aRefusedKeyGivesAClearMessageWithoutTheKey() async throws {
        let composio = FakeComposio { $0.exceptions = [.init(request: "Gmail profile", status: 401)] }
        let message = try await refusal { try await mailbox(composio).headers(in: range) }
        #expect(message.contains("API key"))
        #expect(!message.contains("ak_secret"))
    }

    @Test func aKeyThatCannotBeSentIsRefusedWithoutARequest() async throws {
        let composio = FakeComposio()
        for key in ["", "ak_\u{7}secret", "ключ"] {
            let mailbox = ComposioMailbox(
                address: "owner@example.com", accountID: "ca_1", client: composio.client(key: key))
            _ = try await refusal { try await mailbox.headers(in: range) }
        }
        #expect(composio.requests.isEmpty)
    }

    @Test func aKeyIsNeverPrinted() {
        let key = ComposioKey("ak_secret")
        var dumped = ""
        dump(key, to: &dumped)
        for text in ["\(key)", String(reflecting: key), dumped] { #expect(!text.contains("secret")) }
    }

    /// Composio reports an ended connection itself, and passes on Google's refusal when it finds out first.
    @Test(arguments: [
        FakeComposio.Exception(request: "Gmail messages", status: 200, body: #"{"status":401,"data":{"error":{"code":401}}}"#),
        FakeComposio.Exception(
            request: "Gmail messages", status: 200,
            body: #"{"status":403,"data":{"error":{"code":403,"errors":[{"reason":"insufficientPermissions"}]}}}"#),
    ])
    func anEndedConnectionAsksToSignInAgain(answer: FakeComposio.Exception) async throws {
        let refusedByGoogle = FakeComposio { $0.exceptions = [answer] }
        #expect(try await refusal { try await mailbox(refusedByGoogle).headers(in: range) }.contains("Sign in"))

        let expired = FakeComposio { $0.statuses["ca_1"] = "EXPIRED" }
        #expect(try await refusal { try await mailbox(expired).headers(in: range) }.contains("Sign in"))
    }

    // MARK: Limits and failures

    @Test func limitsAreWaitedOutAndNoEmailIsLost() async throws {
        let composio = FakeComposio {
            $0.messages = [receipt]
            $0.exceptions = [
                .init(request: "Gmail messages", status: 429, headers: ["Retry-After": "12"]),
                .init(request: "Gmail messages/\(receipt.id)", status: 502),
                .init(
                    request: "Gmail messages/\(receipt.id)", status: 200,
                    body: #"{"status":403,"data":{"error":{"code":403,"errors":[{"reason":"userRateLimitExceeded"}]}}}"#),
                .init(request: "Gmail messages/\(receipt.id)", status: 200, body: #"{"status":429,"data":null}"#),
            ]
        }
        #expect(try await mailbox(composio).headers(in: range).count == 1)
        #expect(composio.pauses == [.seconds(12), .seconds(2), .seconds(4), .seconds(8)])
    }

    @Test(arguments: [
        FakeComposio.Exception(request: "Gmail profile", status: 503),
        FakeComposio.Exception(request: "Gmail profile", status: 402),
        FakeComposio.Exception(
            request: "Gmail profile", status: 200,
            body: #"{"status":403,"data":{"error":{"errors":[{"reason":"dailyLimitExceeded"}]}}}"#),
    ])
    func aLastingLimitIsNotARefusedSignIn(answer: FakeComposio.Exception) async throws {
        let composio = FakeComposio { $0.exceptions = Array(repeating: answer, count: 20) }
        let error = await #expect(throws: MailboxError.self) { try await mailbox(composio).headers(in: range) }
        guard case .unreachable = error else {
            Issue.record("Got \(String(describing: error))")
            return
        }
        #expect(composio.requests.count < 10)
    }

    @Test(arguments: [
        #"{"status":200}"#, #"{"status":200,"data":[]}"#, "<html>", "",
        #"{"status":200,"data":{"id":"not hex","internalDate":"1"}}"#,
        #"{"status":200,"data":{"id":"18c","internalDate":"soon"}}"#, #"{"status":400,"data":"ak_secret"}"#,
    ])
    func brokenAnswersAreErrorsNotCrashes(body: String) async throws {
        let composio = FakeComposio {
            $0.messages = [receipt]
            $0.exceptions = [.init(request: "Gmail messages/\(receipt.id)", status: 200, body: body)]
        }
        let error = await #expect(throws: MailboxError.self) { try await mailbox(composio).headers(in: range) }
        guard case .unexpectedResponse(let message) = error else {
            Issue.record("Got \(String(describing: error))")
            return
        }
        #expect(!message.contains("ak_secret"))
    }

    private func refusal(_ step: () async throws -> some Any) async throws -> String {
        let error = await #expect(throws: MailboxError.self) { _ = try await step() }
        guard case .signInRefused(let message) = error else {
            Issue.record("Expected a refused sign-in, got \(String(describing: error))")
            return ""
        }
        return message
    }
}
