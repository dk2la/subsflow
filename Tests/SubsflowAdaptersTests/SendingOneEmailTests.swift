import Foundation
import SubsflowCore
import Testing

@testable import SubsflowAdapters

/// One unreadable Receipt sent to OpenRouter through either connection.
@Suite struct SendingOneEmailTests {
    private struct Unable: ReceiptReader {
        func checkReady() {}
        func read(_ email: Email) -> ReadingResult { .couldNotRead(reason: "Made up") }
    }

    private struct Connector: MailboxConnector {
        let mailbox: any Mailbox
        func open(_ mailbox: ConnectedMailbox, secret: Secret) -> any Mailbox { self.mailbox }
    }

    private let address = "owner@example.com"
    /// `1278455344230334865` in IMAP and `11bdfc5cae0c8191` in the Gmail API are one number.
    private let id = GmailMessageID(1_278_455_344_230_334_865)
    private let source = crlf(
        "From: billing@streamly.example\nSubject: Your receipt\nContent-Type: text/plain; charset=utf-8\n\nYou paid €9.99\n")

    /// Sends the email through a connection, and returns what OpenRouter got and what the email turned out to be.
    private func send(through mailbox: any Mailbox) async throws -> (sent: [Data?], outcome: ScannedEmail.Outcome) {
        let server = ScriptedOpenRouter(chat: [
            .answer(
                #"{"isReceipt":true,"items":[{"service":"Streamly","payment":"subscription","amount":9.99,"currency":"EUR","date":null,"renewalUnit":"month","renewalCount":1,"isTrial":false}]}"#
            )
        ])
        let (secrets, storage) = (InMemorySecrets(), InMemoryStorage())
        await secrets.save(Secret("made up"), for: .appPassword(address))
        await secrets.save(Secret(ScriptedOpenRouter.key), for: .openRouterKey)
        await storage.connectMailbox(address, through: .appPassword)
        let core = Subsflow(
            reader: Unable(), storage: storage, connector: Connector(mailbox: mailbox), secrets: secrets,
            openRouter: server.service())
        await core.chooseOpenRouterModel(ScriptedOpenRouter.model)
        // It was found by an earlier Scan, whichever connection that used.
        var email = email(id.value, from: "billing@streamly.example", "Your receipt", "You paid €9.99")
        email.header.date = try Date("2026-12-20T08:00:00Z", strategy: .iso8601)
        try await core.scan(FakeMailbox(emails: [email]), december)

        let outcome = try await core.readWithOpenRouter(id, in: address)
        #expect(server.requests.count == 1)
        return (server.chats.map(\.httpBody), outcome)
    }

    @Test func bothConnectionsDownloadOnlyThatEmailAndGiveTheSameResult() async throws {
        let imap = ScriptedServer(
            opening + [
                ("A4 UID SEARCH X-GM-MSGID 1278455344230334865", "* SEARCH 7\r\nA4 OK done\r\n"),
                (
                    "A5 UID FETCH 7 (BODY.PEEK[]<0.1000000>)",
                    "* 1 FETCH (UID 7 BODY[]<0> \(literal(source)))\r\nA5 OK done\r\n"
                ),
            ])
        let composio = FakeComposio {
            $0.messages = [.init(id: "11bdfc5cae0c8191", internalDate: "1", headers: [], source: source)]
        }

        let first = try await send(
            through: IMAPMailbox(address: address, password: AppPassword("abcdefghijklmnop"), transport: { imap }))
        let second = try await send(
            through: ComposioMailbox(address: address, accountID: "ca_1", client: composio.client()))

        #expect(first.sent.count == 1)
        #expect(first.sent == second.sent)
        #expect(first.outcome == second.outcome)
        guard case .receipts(let receipts) = first.outcome else { return #expect(Bool(false), "It was read") }
        #expect(receipts.map(\.item.service) == ["Streamly"])
        #expect(composio.requests.map(\.name) == ["Gmail profile", "Gmail messages/11bdfc5cae0c8191"])
        #expect(imap.isClosed)
    }
}
