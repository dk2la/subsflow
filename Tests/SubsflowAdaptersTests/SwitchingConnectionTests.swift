import Foundation
import SubsflowCore
import Testing

@testable import SubsflowAdapters

/// The same made-up email through both connections. `SubsflowConnectionTests` checks the same thing against a
/// real Mailbox.
@Suite struct SwitchingConnectionTests {
    private struct Reader: ReceiptReader {
        func checkReady() async throws {}
        func read(_ email: Email) async throws -> ReadingResult {
            .items([ReceiptItem(service: "Streamly", kind: .subscription, price: Money(9.99, "EUR"))])
        }
    }

    private let range = ScanRange.between(
        DateInterval(
            start: try! Date("2026-11-30T10:00:00Z", strategy: .iso8601),
            end: try! Date("2026-12-26T12:00:00Z", strategy: .iso8601)))
    private let source = crlf("From: billing@streamly.example\nSubject: Your receipt\n\nYou paid €9.99\n")

    /// `X-GM-MSGID 1278455344230334865` and the Gmail API's `11bdfc5cae0c8191` are one number.
    private var appPassword: IMAPMailbox {
        let server = ScriptedServer(
            opening + [
                ("A4 UID SEARCH SINCE 29-Nov-2026 BEFORE 28-Dec-2026", "* SEARCH 7\r\nA4 OK done\r\n"),
                (
                    "A5 UID FETCH 7 (X-GM-MSGID INTERNALDATE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)])",
                    #"* 1 FETCH (X-GM-MSGID 1278455344230334865 UID 7 INTERNALDATE "01-Dec-2026 02:30:00 +0000" BODY[HEADER.FIELDS (FROM SUBJECT)] "#
                        + literal(crlf("From: billing@streamly.example\nSubject: Your receipt\n\n")) + ")\r\nA5 OK done\r\n"
                ),
                (
                    "A6 UID FETCH 7 (BODY.PEEK[]<0.1000000>)",
                    "* 1 FETCH (UID 7 BODY[]<0> \(literal(source)))\r\nA6 OK done\r\n"
                ),
            ])
        return IMAPMailbox(
            address: "owner@example.com", password: AppPassword("abcdefghijklmnop"), transport: { server })
    }

    private var composio: ComposioMailbox {
        let composio = FakeComposio {
            $0.messages = [
                .init(
                    id: "11bdfc5cae0c8191", internalDate: "1796092200000",
                    headers: [("From", "billing@streamly.example"), ("Subject", "Your receipt")], source: source)
            ]
        }
        return ComposioMailbox(address: "owner@example.com", accountID: "ca_1", client: composio.client())
    }

    @Test(arguments: [true, false])
    func scanningThroughOneConnectionAndThenTheOtherCreatesNoDuplicates(composioFirst: Bool) async throws {
        let core = Subsflow(reader: Reader(), storage: InMemoryStorage())
        let mailboxes: [any Mailbox] = composioFirst ? [composio, appPassword] : [appPassword, composio]

        let first = try await core.scan(mailboxes[0], range)
        let second = try await core.scan(mailboxes[1], range)

        #expect(first.receipts.count == 1)
        #expect(second.receipts.isEmpty && second.alreadyScanned == 1)
        #expect(try await core.findings().map(\.receipts.count) == [1])
    }

    /// Through the app's own connector, with a made-up Composio project.
    @Test func aMailboxIsConnectedScannedAndDisconnectedThroughComposio() async throws {
        let composio = FakeComposio {
            ($0.addresses, $0.statuses) = ([:], [:])
            $0.nextAccount = ("ca_new", "owner@example.com", ["INITIATED", "ACTIVE"])
            $0.messages = [
                .init(
                    id: "11bdfc5cae0c8191", internalDate: "1796092200000",
                    headers: [("From", "billing@streamly.example"), ("Subject", "Your receipt")], source: source)
            ]
        }
        let core = Subsflow(
            reader: Reader(), storage: InMemoryStorage(), connector: GmailConnector { _ in composio.client() },
            secrets: InMemorySecrets())

        try await core.connectThroughComposio("owner@example.com", key: Secret("ak_secret")) { _ in }
        #expect(try await core.mailboxes().map(\.connection) == [.composio(account: "ca_new")])
        #expect(try await core.scan("owner@example.com", range).receipts.count == 1)

        #expect(try await core.disconnect("owner@example.com").isEmpty)
        #expect(composio.requests.last?.name == "DELETE connected_accounts/ca_new")
        #expect(composio.requests.last?.query == ["revoke_on_delete": "true"])
    }
}
