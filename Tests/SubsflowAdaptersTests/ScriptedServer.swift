import Foundation
import Synchronization

@testable import SubsflowAdapters

/// Plays a made-up IMAP conversation: each expected command, and what the server says after it.
final class ScriptedServer: IMAPTransport {
    struct UnexpectedCommand: Error { var command: String }

    private struct State {
        var script: [(command: String, reply: Data)]
        var pending: Data
        var commands: [String] = []
        var isClosed = false
    }

    private let state: Mutex<State>
    private let chunkSize: Int

    init(greeting: String = "* OK ready\r\n", chunkSize: Int = .max, _ script: [(String, String)]) {
        self.chunkSize = chunkSize
        state = Mutex(
            State(script: script.map { ($0.0, Data($0.1.utf8)) }, pending: Data(greeting.utf8)))
    }

    var commands: [String] { state.withLock { $0.commands } }
    var isClosed: Bool { state.withLock { $0.isClosed } }

    func open() async throws {}

    func send(_ data: Data) async throws {
        let command = String(decoding: data, as: UTF8.self)
        try state.withLock { state in
            state.commands.append(command)
            guard let next = state.script.first, next.command + "\r\n" == command else {
                throw UnexpectedCommand(command: command)
            }
            state.script.removeFirst()
            state.pending.append(next.reply)
        }
    }

    func receive() async throws -> Data {
        try state.withLock { state in
            guard !state.pending.isEmpty else { throw IMAPTransportError.closed }
            let chunk = Data(state.pending.prefix(chunkSize))
            state.pending = Data(state.pending.dropFirst(chunk.count))
            return chunk
        }
    }

    func close() { state.withLock { $0.isClosed = true } }
}

/// `{size}` and the content, as IMAP sends anything longer than a line.
func literal(_ content: String) -> String { "{\(content.utf8.count)}\r\n\(content)" }

func crlf(_ text: String) -> String { text.replacing("\n", with: "\r\n") }

/// Sign-in and opening All Mail, which begin every conversation.
let opening: [(String, String)] = [
    (#"A1 LOGIN "owner@example.com" "abcdefghijklmnop""#, "* CAPABILITY IMAP4rev1 X-GM-EXT-1\r\nA1 OK done\r\n"),
    (
        #"A2 LIST "" "*""#,
        crlf(
            #"""
            * LIST (\HasNoChildren) "/" "INBOX"
            * LIST (\HasChildren \Noselect) "/" "[Gmail]"
            * LIST (\All \HasNoChildren) "/" "[Gmail]/Alle &ANw-ber (\"Mail\")"
            * LIST (\HasNoChildren \Trash) "/" "[Gmail]/Trash"
            A2 OK Success

            """#)
    ),
    (
        #"A3 EXAMINE "[Gmail]/Alle &ANw-ber (\"Mail\")""#,
        "* FLAGS (\\Seen)\r\n* OK [PERMANENTFLAGS ()] none (permitted\r\n* 3 EXISTS\r\nA3 OK [READ-ONLY] done\r\n"
    ),
]
