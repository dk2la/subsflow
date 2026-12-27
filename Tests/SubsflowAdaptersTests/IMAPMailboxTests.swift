import Foundation
import SubsflowCore
import Testing

@testable import SubsflowAdapters

@Suite struct IMAPMailboxTests {
    private func mailbox(_ server: ScriptedServer, password: String = "abcd efgh ijkl mnop") -> IMAPMailbox {
        IMAPMailbox(address: "owner@example.com", password: AppPassword(password), transport: { server })
    }

    private func date(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

    private var range: DateInterval {
        DateInterval(start: date("2026-11-30T10:00:00Z"), end: date("2026-12-26T12:00:00Z"))
    }

    private let search = "A4 UID SEARCH SINCE 29-Nov-2026 BEFORE 28-Dec-2026"
    private func fetchHeaders(_ uids: String, tag: String = "A5") -> String {
        "\(tag) UID FETCH \(uids) (X-GM-MSGID INTERNALDATE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)])"
    }

    private let firstHeader =
        #"* 1 FETCH (X-GM-MSGID 1278455344230334865 UID 7 INTERNALDATE " 1-Dec-2026 09:30:00 +0700" BODY[HEADER.FIELDS (FROM SUBJECT)] "#
        + literal(
            "From: =?UTF-8?Q?Stre=C3=A4mly?= <billing@streamly.example>\r\nSubject: Your receipt\r\n (December)\r\n\r\n")
        + ")\r\n"

    @Test(arguments: [Int.max, 1, 7])
    func headersCarryTheGmailMessageID(chunkSize: Int) async throws {
        let server = ScriptedServer(
            chunkSize: chunkSize,
            opening + [
                (search, "* SEARCH 7 9\r\nA4 OK done\r\n"),
                (
                    fetchHeaders("7,9"),
                    firstHeader
                        + #"* 2 FETCH (UID 9 X-GM-MSGID 18446744073709551615 INTERNALDATE "02-Dec-2026 00:00:00 +0000" BODY[HEADER.FIELDS (FROM SUBJECT)] "#
                        + literal("Subject: =?utf-8?B?0KfQtdC6?=\r\n\r\n") + ")\r\n* 4 EXISTS\r\nA5 OK done\r\n"
                ),
            ])

        let headers = try await mailbox(server).headers(in: range)

        #expect(
            headers == [
                EmailHeader(
                    id: GmailMessageID(1_278_455_344_230_334_865), sender: "Streämly <billing@streamly.example>",
                    subject: "Your receipt (December)", date: date("2026-12-01T02:30:00Z")),
                EmailHeader(id: GmailMessageID(.max), sender: "", subject: "Чек", date: date("2026-12-02T00:00:00Z")),
            ])
    }

    @Test func noEmailInTheRange() async throws {
        let server = ScriptedServer(opening + [(search, "* SEARCH\r\nA4 OK done\r\n")])
        #expect(try await mailbox(server).headers(in: range).isEmpty)
    }

    @Test func manyHeadersAreFetchedInBatches() async throws {
        let uids = (1...450).map(String.init)
        let server = ScriptedServer(
            opening + [
                (search, "* SEARCH \(uids.joined(separator: " "))\r\nA4 OK done\r\n"),
                (fetchHeaders(uids[0..<200].joined(separator: ",")), "A5 OK done\r\n"),
                (fetchHeaders(uids[200..<400].joined(separator: ","), tag: "A6"), "A6 OK done\r\n"),
                (fetchHeaders(uids[400..<450].joined(separator: ","), tag: "A7"), "A7 OK done\r\n"),
            ])
        #expect(try await mailbox(server).headers(in: range).isEmpty)
        #expect(server.commands.count == 7)
    }

    @Test func textIsFetchedWithoutMarkingTheEmailAsRead() async throws {
        let email = crlf("Content-Type: text/plain; charset=utf-8\n\nYou paid €9.99\n")
        let server = ScriptedServer(
            opening + [
                (search, "* SEARCH 7\r\nA4 OK done\r\n"),
                (fetchHeaders("7"), firstHeader + "A5 OK done\r\n"),
                (
                    "A6 UID FETCH 7 (BODY.PEEK[]<0.1000000>)",
                    "* 1 FETCH (UID 7 BODY[]<0> \(literal(email)))\r\nA6 OK done\r\n"
                ),
            ])
        let mailbox = mailbox(server)
        let id = try #require(try await mailbox.headers(in: range).first?.id)

        #expect(try await mailbox.text(of: id) == "You paid €9.99")
        // EXAMINE opens the folder read-only, and PEEK leaves the email unread.
        let verbs = server.commands.map { $0.split(separator: " ").dropFirst().first.map(String.init) }
        #expect(Set(verbs) == ["LOGIN", "LIST", "EXAMINE", "UID"])
        #expect(server.commands.allSatisfy { !$0.contains("BODY[") })
    }

    @Test func textOfAnEmailNotListedYetIsFoundByItsGmailMessageID() async throws {
        let server = ScriptedServer(
            opening + [
                ("A4 UID SEARCH X-GM-MSGID 42", "* SEARCH 3\r\nA4 OK done\r\n"),
                ("A5 UID FETCH 3 (BODY.PEEK[]<0.1000000>)", "* 1 FETCH (UID 3 BODY[] \"\\r\\nHi\")\r\nA5 OK done\r\n"),
                ("A6 UID SEARCH X-GM-MSGID 43", "* SEARCH\r\nA6 OK done\r\n"),
            ])
        let mailbox = mailbox(server)
        #expect(try await mailbox.text(of: GmailMessageID(42)) != nil)
        #expect(try await mailbox.text(of: GmailMessageID(43)) == nil)
    }

    @Test(arguments: [
        "A1 NO [AUTHENTICATIONFAILED] Invalid credentials (Failure)\r\n",
        "* NO [WEBALERT https://accounts.example/x] Web login required.\r\nA1 NO [ALERT] Application-specific password required\r\n",
        "A1 BAD Could not parse command\r\n",
    ])
    func aRefusedPasswordGivesAClearMessageWithoutThePassword(reply: String) async throws {
        let server = ScriptedServer([(opening[0].0, reply)])
        let error = await #expect(throws: MailboxError.self) { try await mailbox(server).headers(in: range) }
        guard case .signInRefused(let message) = error else {
            Issue.record("Expected a refused sign-in, got \(String(describing: error))")
            return
        }
        #expect(message.contains("app password"))
        #expect(!message.contains("abcd"))
        #expect(server.isClosed)
    }

    @Test func aTemporaryProblemIsNotARefusedPassword() async throws {
        let server = ScriptedServer([(opening[0].0, "A1 NO [UNAVAILABLE] Temporary System Error\r\n")])
        let error = await #expect(throws: MailboxError.self) { try await mailbox(server).headers(in: range) }
        guard case .unreachable = error else {
            Issue.record("Got \(String(describing: error))")
            return
        }
    }

    @Test func aPasswordCannotSmuggleInACommand() async throws {
        let server = ScriptedServer([])
        await #expect(throws: MailboxError.self) {
            try await mailbox(server, password: "abcd\u{1}\"\\é").headers(in: range)
        }
        #expect(server.commands.isEmpty)
    }

    @Test func aPasswordIsNeverPrinted() {
        let password = AppPassword("abcd efgh ijkl mnop")
        var dumped = ""
        dump(password, to: &dumped)
        for text in ["\(password)", String(reflecting: password), dumped] { #expect(!text.contains("abcd")) }
    }

    @Test func allMailHiddenFromIMAPIsExplained() async throws {
        let server = ScriptedServer([
            opening[0], (opening[1].0, "* LIST (\\HasNoChildren) \"/\" \"INBOX\"\r\nA2 OK Success\r\n"),
        ])
        let error = await #expect(throws: MailboxError.self) { try await mailbox(server).headers(in: range) }
        #expect(error?.localizedDescription.contains("All Mail") == true)
    }

    @Test func aLostConnectionIsReportedAndTheNextCallReconnects() async throws {
        let servers = ServerQueue([
            ScriptedServer(opening + [(search, "* SEARCH 7\r\n")]),
            ScriptedServer(opening + [(search, "* SEARCH\r\nA4 OK done\r\n")]),
        ])
        let mailbox = IMAPMailbox(
            address: "owner@example.com", password: AppPassword("abcdefghijklmnop"), transport: { servers.next() })
        let error = await #expect(throws: MailboxError.self) { try await mailbox.headers(in: range) }
        guard case .unreachable = error else {
            Issue.record("Got \(String(describing: error))")
            return
        }
        #expect(try await mailbox.headers(in: range).isEmpty)
    }

    @Test(arguments: [
        "* 1 FETCH (UID 7 X-GM-MSGID\r\nA5 OK done\r\n",
        "* 1 FETCH (UID 7 BODY[] {99999999999999999999}\r\nA5 OK done\r\n",
        "* 1 FETCH (UID 7 BODY[] {999999999999}\r\nA5 OK done\r\n",
        "* 1 FETCH ((((((((((((((((((((((((((((((((((((((((\r\nA5 OK done\r\n",
        "A5 NO [THROTTLED]\r\n",
        "* BYE Too much traffic\r\n",
    ])
    func brokenRepliesAreErrorsNotCrashes(reply: String) async throws {
        let server = ScriptedServer(
            opening + [(search, "* SEARCH 7\r\nA4 OK done\r\n"), (fetchHeaders("7"), reply)])
        await #expect(throws: MailboxError.self) { try await mailbox(server).headers(in: range) }
    }
}

final class ServerQueue: @unchecked Sendable {
    private var servers: [ScriptedServer]
    init(_ servers: [ScriptedServer]) { self.servers = servers }
    func next() -> ScriptedServer { servers.removeFirst() }
}
