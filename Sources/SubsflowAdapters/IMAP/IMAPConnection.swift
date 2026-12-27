import Foundation
import SubsflowCore

/// One IMAP conversation. It can only send commands that leave the Mailbox as it is.
actor IMAPConnection {
    private enum Status { case ok, no, bad }

    /// Larger than any reply we ask for.
    private static let maximumLiteral = 16 << 20

    private let transport: any IMAPTransport
    private var buffer = Data()
    private var lastTag = 0

    private init(_ transport: any IMAPTransport) { self.transport = transport }

    /// Connects, signs in and opens All Mail read-only.
    static func open(_ transport: any IMAPTransport, address: String, password: AppPassword) async throws
        -> IMAPConnection
    {
        let connection = IMAPConnection(transport)
        do {
            try await connection.begin(address: address, password: password)
            return connection
        } catch {
            transport.close()
            throw error
        }
    }

    nonisolated func close() { transport.close() }

    func search(_ criteria: String) async throws -> [UInt32] {
        try await run("UID SEARCH \(criteria)").flatMap { response -> [UInt32] in
            guard response.firstLine.uppercased().hasPrefix("* SEARCH") else { return [] }
            return response.firstLine.split(separator: " ").dropFirst(2).compactMap { UInt32($0) }
        }
    }

    /// Fetches the given items, each email as a dictionary from item name to value.
    func fetch(_ uids: some Sequence<UInt32>, _ items: String) async throws -> [[String: IMAPValue]] {
        let set = uids.map(String.init).joined(separator: ",")
        return try await run("UID FETCH \(set) (\(items))").compactMap { response in
            let words = response.firstLine.split(separator: " ", maxSplits: 3)
            guard words.count > 2, words[2].uppercased() == "FETCH" else { return nil }
            guard let values = try? response.values(), values.count == 4, let fields = values[3].list else {
                throw MailboxError.unexpectedResponse("Gmail sent an email in a form Subsflow can't read.")
            }
            var email: [String: IMAPValue] = [:]
            for index in stride(from: 0, to: fields.count - 1, by: 2) {
                guard let name = fields[index].text?.uppercased() else { continue }
                // BODY[] can come back as BODY[]<0>, and with its arguments spelled differently.
                email[name.hasPrefix("BODY[") ? "BODY" : name] = fields[index + 1]
            }
            return email
        }
    }

    // MARK: Opening

    private func begin(address: String, password: AppPassword) async throws {
        guard let user = quoted(address) else {
            throw MailboxError.signInRefused("The Gmail address contains characters that can't be used.")
        }
        guard !password.value.isEmpty, let secret = quoted(password.value) else {
            throw MailboxError.signInRefused(
                "That doesn't look like an app password, which is 16 letters. Copy it from your Google account again.")
        }
        do { try await transport.open() } catch { throw unreachable(error) }
        guard try await response().firstLine.uppercased().hasPrefix("* OK") else {
            throw MailboxError.unreachable("Gmail isn't accepting connections at the moment. Try again later.")
        }
        try await signIn(user: user, secret: secret, address: address)
        _ = try await run("EXAMINE \(try await allMail())")
    }

    private func signIn(user: String, secret: String, address: String) async throws {
        let (status, text, _) = try await exchange("LOGIN \(user) \(secret)")
        guard status != .ok else { return }
        if isTemporary(text) {
            throw MailboxError.unreachable("Gmail couldn't sign in at the moment. Try again later.")
        }
        throw MailboxError.signInRefused(
            """
            Google refused the app password for \(address). Check the address and the app password. \
            An app password needs 2-Step Verification, and some accounts don't allow them. \
            You can create one at https://myaccount.google.com/apppasswords
            """)
    }

    /// The quoted name of the folder with every email. Its name depends on the account's language, so it is
    /// found by its `\All` mark.
    private func allMail() async throws -> String {
        for response in try await run(#"LIST "" "*""#) {
            guard response.firstLine.uppercased().hasPrefix("* LIST"), let values = try? response.values(),
                values.count == 5, let marks = values[2].list, let name = values[4].text,
                marks.contains(where: { $0.text?.lowercased() == #"\all"# }), let folder = quoted(name)
            else { continue }
            return folder
        }
        throw MailboxError.unexpectedResponse(
            "Gmail's All Mail folder is hidden from IMAP. In Gmail, open Settings > Labels and turn on \"Show in IMAP\" for All Mail."
        )
    }

    /// A quoted IMAP string, or nil if the text could break out of one.
    private func quoted(_ text: String) -> String? {
        guard text.utf8.allSatisfy({ (0x20...0x7E).contains($0) }) else { return nil }
        return "\"" + text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"") + "\""
    }

    // MARK: Talking to the server

    /// Sends a command that is expected to succeed and returns the data it produced.
    private func run(_ command: String) async throws -> [IMAPResponse] {
        let (status, text, responses) = try await exchange(command)
        guard status == .ok else {
            if isTemporary(text) {
                throw MailboxError.unreachable("Gmail is limiting access at the moment. Try again later.")
            }
            throw MailboxError.unexpectedResponse("Gmail refused a request: \(text)")
        }
        return responses
    }

    private func exchange(_ command: String) async throws -> (Status, text: String, [IMAPResponse]) {
        lastTag += 1
        let tag = "A\(lastTag)"
        do { try await transport.send(Data("\(tag) \(command)\r\n".utf8)) } catch { throw unreachable(error) }

        var responses: [IMAPResponse] = []
        while true {
            let response = try await response()
            let line = response.firstLine
            if line.hasPrefix("\(tag) ") {
                let words = line.split(separator: " ", maxSplits: 2).map(String.init)
                let status: Status =
                    switch words.count > 1 ? words[1].uppercased() : "" {
                    case "OK": .ok
                    case "NO": .no
                    default: .bad
                    }
                return (status, words.count > 2 ? words[2] : "", responses)
            }
            if line.uppercased().hasPrefix("* BYE") {
                throw MailboxError.unreachable("Gmail closed the connection. Try again later.")
            }
            responses.append(response)
        }
    }

    private func isTemporary(_ text: String) -> Bool {
        let text = text.uppercased()
        return ["[UNAVAILABLE]", "[THROTTLED]", "[OVERQUOTA]", "TOO MANY", "TEMPORARY"].contains { text.contains($0) }
    }

    private func response() async throws -> IMAPResponse {
        var pieces: [IMAPResponse.Piece] = []
        while true {
            let line = try await line()
            guard let size = try literalSize(at: line) else {
                pieces.append(.text(line))
                return IMAPResponse(pieces: pieces)
            }
            pieces.append(.text(line.prefix(upTo: line.lastIndex(of: UInt8(ascii: "{"))!)))
            while buffer.count < size { try await receive() }
            pieces.append(.literal(Data(buffer.prefix(size))))
            buffer = Data(buffer.dropFirst(size))
        }
    }

    /// The size in a line ending in `{size}`, which means that many raw bytes follow it.
    private func literalSize(at line: Data) throws -> Int? {
        guard line.last == UInt8(ascii: "}"), let start = line.lastIndex(of: UInt8(ascii: "{")) else { return nil }
        let digits = line[line.index(after: start)...].dropLast()
        guard !digits.isEmpty, digits.allSatisfy({ (0x30...0x39).contains($0) }) else { return nil }
        guard let size = Int(String(decoding: digits, as: UTF8.self)), size <= Self.maximumLiteral else {
            throw MailboxError.unexpectedResponse("Gmail sent more than Subsflow asked for.")
        }
        return size
    }

    private func line() async throws -> Data {
        while true {
            if let end = buffer.firstRange(of: Data("\r\n".utf8)) {
                let line = Data(buffer[..<end.lowerBound])
                buffer = Data(buffer[end.upperBound...])
                return line
            }
            guard buffer.count <= Self.maximumLiteral else {
                throw MailboxError.unexpectedResponse("Gmail sent more than Subsflow asked for.")
            }
            try await receive()
        }
    }

    private func receive() async throws {
        do { buffer.append(try await transport.receive()) } catch { throw unreachable(error) }
    }

    private func unreachable(_ error: any Error) -> any Error {
        if Task.isCancelled { return CancellationError() }
        return switch error {
        case IMAPTransportError.closed: MailboxError.unreachable("The connection to Gmail was lost. Try again.")
        case IMAPTransportError.timedOut: MailboxError.unreachable("Gmail didn't answer in time. Try again.")
        case IMAPTransportError.failed(let reason): MailboxError.unreachable("Couldn't reach Gmail: \(reason)")
        default: error
        }
    }
}
