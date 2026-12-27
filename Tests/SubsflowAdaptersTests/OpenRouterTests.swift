import Foundation
import SubsflowCore
import Testing

@testable import SubsflowAdapters

private let streamly =
    #"{"isReceipt":true,"items":[{"service":"Streamly","payment":"subscription","amount":9.99,"currency":"EUR","date":null,"renewalUnit":"month","renewalCount":1,"isTrial":false}]}"#

@Suite struct OpenRouterTests {
    private let receipt = email(1, "Your receipt from Streamly", "You paid €9.99")

    @Test func aReceiptReadByOpenRouterBecomesAFinding() async throws {
        let server = ScriptedOpenRouter(chat: [.answer(streamly)])
        let core = Subsflow(reader: server.reader(), storage: InMemoryStorage())

        try await core.scan(FakeMailbox(emails: [receipt]), december)

        let finding = try #require(try await core.findings().first)
        #expect(finding.service == "Streamly")
        #expect(finding.latest.item.price == Money(Decimal(string: "9.99")!, "EUR"))
        #expect(finding.latest.item.renewal == RenewalInterval(1, .month))
    }

    @Test func onlyEmailsThatLookLikeReceiptsAreSent() async throws {
        let server = ScriptedOpenRouter(chat: [.answer(streamly)])
        let mailbox = FakeMailbox(emails: [
            receipt,
            email(2, from: "Sam <sam@friends.example>", "Lunch on Friday?", "PRIVATE lunch for €9.99"),
            email(3, from: "Streamly <hi@streamly.example>", "Welcome to Premium", "PRIVATE welcome without an amount"),
        ])

        try await Subsflow(reader: server.reader(), storage: InMemoryStorage()).scan(mailbox, december)

        let sent = server.requests.map { String(decoding: $0.httpBody ?? Data(), as: UTF8.self) }
        #expect(sent.count { $0.contains("You paid") } == 1)
        #expect(server.chats.count == 1)
        #expect(!sent.contains { $0.contains("PRIVATE") || $0.contains("Lunch") })
    }

    // MARK: The request

    @Test func theRequestAsksTheChosenModelForStructuredOutput() async throws {
        let server = ScriptedOpenRouter(chat: [.answer(streamly)])
        _ = try await server.reader(model: " example/reader-1\n").read(receipt)

        let request = try #require(server.chats.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://openrouter.ai/api/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(ScriptedOpenRouter.key)")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")

        let body = try #require(try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
        #expect(body["model"] as? String == "example/reader-1")
        let messages = try #require(body["messages"] as? [[String: String]])
        #expect(messages.map { $0["role"] } == ["system", "user"])
        #expect(messages[1]["content"]?.contains("You paid €9.99") == true)
        // Only providers that follow the schema and don't keep what they receive.
        let provider = try #require(body["provider"] as? [String: Any])
        #expect(provider["require_parameters"] as? Bool == true)
        #expect(provider["data_collection"] as? String == "deny")
        let format = try #require(body["response_format"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema")
        #expect((format["json_schema"] as? [String: Any])?["strict"] as? Bool == true)
    }

    /// Strict structured output needs every property required, with null for a missing one, and no others.
    @Test func theSchemaIsStrict() async throws {
        let server = ScriptedOpenRouter(chat: [.answer(streamly)])
        _ = try await server.reader().read(receipt)

        let body = try JSONSerialization.jsonObject(with: server.chats[0].httpBody!) as? [String: Any]
        let format = (body?["response_format"] as? [String: Any])?["json_schema"] as? [String: Any]
        let schema = try #require(format?["schema"] as? [String: Any])
        #expect(Set(try #require(schema["required"] as? [String])) == ["isReceipt", "items"])
        #expect(schema["additionalProperties"] as? Bool == false)
        #expect(Set(schema.keys).isDisjoint(with: ["x-order", "title"]))

        let definition = try #require((schema["$defs"] as? [String: [String: Any]])?.values.first)
        let properties = try #require(definition["properties"] as? [String: [String: Any]])
        let names: Set = ["service", "payment", "amount", "currency", "date", "renewalUnit", "renewalCount", "isTrial"]
        #expect(Set(properties.keys) == names)
        #expect(Set(try #require(definition["required"] as? [String])) == names)
        #expect(definition["additionalProperties"] as? Bool == false)
        for name in names {
            let choices = properties[name]?["anyOf"] as? [[String: Any]]
            let canBeNull = choices?.contains { $0["type"] as? String == "null" } ?? false
            #expect(canBeNull == !["service", "payment", "isTrial"].contains(name), "\(name)")
        }
    }

    @Test func aVeryLongEmailIsShortened() async throws {
        let server = ScriptedOpenRouter(chat: [.answer(streamly)])
        _ = try await server.reader().read(email(1, "Your receipt", String(repeating: "a", count: 1_000_000)))
        #expect(server.chats[0].httpBody!.count < 60_000)
    }

    // MARK: Answers

    @Test func anEmailWithoutTextIsNotSent() async throws {
        let server = ScriptedOpenRouter()
        try await expectCouldNotRead(server, email(1, "Your receipt", " \n"))
        #expect(server.requests.isEmpty)
    }

    @Test func anAnswerInsideACodeBlockIsStillRead() async throws {
        let server = ScriptedOpenRouter(chat: [.answer("```json\n\(streamly)\n```")])
        #expect(try await server.reader().read(receipt) != .items([]))
    }

    @Test(arguments: [
        ScriptedOpenRouter.Reply.answer(#"{"isReceipt":true,"items":[{"service":"Str"#, finish: "length"),
        .answer("I can't help with SECRET EMAIL TEXT."),
        .answer(nil, finish: "content_filter", refusal: "SECRET EMAIL TEXT"),
        .answer(""),
        .failure(400, type: "context_length_exceeded"),
        .failure(403, type: "content_policy_violation"),
        .failure(403),
        .failure(403, type: "refusal", httpStatus: 200),
        .failure(413), .failure(422), .failure(408), .failure(504),
        .init(error: URLError(.timedOut)),
    ])
    func anEmailTheModelCannotReadGoesToReview(reply: ScriptedOpenRouter.Reply) async throws {
        try await expectCouldNotRead(ScriptedOpenRouter(chat: [reply]), receipt)
    }

    // MARK: Failures

    @Test(arguments: [
        ScriptedOpenRouter.Reply.failure(401), .failure(402), .failure(404), .failure(429), .failure(500),
        .failure(502), .failure(503), .failure(529),
        .failure(403, limit: "openrouter_key_limit"),
        .failure(502, type: "provider_unavailable", httpStatus: 200),
        .init(status: 302), .init(status: 200, body: "<html>SECRET EMAIL TEXT</html>"),
        .init(error: URLError(.notConnectedToInternet)),
    ])
    func whatAffectsEveryEmailStopsTheScan(reply: ScriptedOpenRouter.Reply) async throws {
        let server = ScriptedOpenRouter(chat: [reply])
        let core = Subsflow(reader: server.reader(), storage: InMemoryStorage())
        let error = await #expect(throws: ReceiptReaderError.self) {
            try await core.scan(FakeMailbox(emails: [receipt]), december)
        }
        expectNoSecrets(error?.localizedDescription)
        #expect(try await core.unreadableReceipts().isEmpty, "The next Scan reads it")
    }

    @Test func aTemporaryFailureIsRetried() async throws {
        let server = ScriptedOpenRouter(chat: [
            .failure(429, headers: ["Retry-After": "7"]), .failure(502, httpStatus: 200), .answer(streamly),
        ])
        guard case .items(let items) = try await server.reader().read(receipt) else {
            Issue.record("Expected it to be read")
            return
        }
        #expect(items.count == 1)
        #expect(server.waits.count == 2)
        #expect(server.waits[0] >= .seconds(7))
    }

    @Test(arguments: [
        ScriptedOpenRouter.Reply.failure(401), .failure(402), .failure(404),
        .failure(429, headers: ["Retry-After": "3600"]), .failure(429, headers: ["X-RateLimit-Reset": "99999999999999"]),
    ])
    func aLastingFailureIsNotRetried(reply: ScriptedOpenRouter.Reply) async throws {
        let server = ScriptedOpenRouter(chat: [reply])
        await #expect(throws: ReceiptReaderError.self) { try await server.reader().read(receipt) }
        #expect(server.chats.count == 1)
    }

    @Test func aTimeoutIsNotRepeated() async throws {
        let server = ScriptedOpenRouter(chat: [.init(error: URLError(.timedOut))])
        try await expectCouldNotRead(server, receipt)
        #expect(server.chats.count == 1)
    }

    @Test func aCancelledRequestIsNotAFailure() async throws {
        let server = ScriptedOpenRouter(chat: [.init(error: URLError(.cancelled))])
        await #expect(throws: CancellationError.self) { try await server.reader().read(receipt) }
    }

    // MARK: Readiness

    @Test func readinessIsCheckedWithoutAPaidCall() async throws {
        let server = ScriptedOpenRouter()
        try await server.reader().checkReady()
        #expect(server.requests.map { $0.url!.path } == ["/api/v1/key", "/api/v1/model/example/reader-1"])
        #expect(server.requests.allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
    }

    @Test(arguments: [
        ScriptedOpenRouter(key: [.failure(401)]),
        ScriptedOpenRouter(key: [.init(body: #"{"data":{"is_management_key":true,"limit_remaining":null}}"#)]),
        ScriptedOpenRouter(key: [.init(body: #"{"data":{"is_management_key":false,"limit_remaining":0}}"#)]),
        ScriptedOpenRouter(model: [.failure(404)]), ScriptedOpenRouter(model: [.failure(403)]),
        ScriptedOpenRouter(model: [.init(body: #"{"data":{"id":"example/reader-1","supported_parameters":["max_tokens"]}}"#)]),
    ])
    func aKeyOrModelThatCannotWorkIsNotReady(server: ScriptedOpenRouter) async throws {
        let error = await #expect(throws: ReceiptReaderError.self) { try await server.reader().checkReady() }
        expectNoSecrets(error?.localizedDescription)
    }

    @Test(arguments: [
        ("", ScriptedOpenRouter.model), ("abcd efgh ijkl mnop", ScriptedOpenRouter.model),
        ("sk-or-v1-with\nnewline", ScriptedOpenRouter.model),
        (ScriptedOpenRouter.key, ""), (ScriptedOpenRouter.key, "no-author"), (ScriptedOpenRouter.key, "a/b?c=d"),
    ])
    func aMistypedKeyOrModelIsNeverSent(key: String, model: String) async throws {
        let server = ScriptedOpenRouter()
        let reader = server.reader(key: key, model: model)
        await #expect(throws: ReceiptReaderError.self) { try await reader.checkReady() }
        await #expect(throws: ReceiptReaderError.self) { try await reader.read(receipt) }
        #expect(server.requests.isEmpty)
    }

    @Test func theKeyIsNeverPrinted() {
        let reader = ScriptedOpenRouter().reader()
        var dumped = "\(reader) \(String(reflecting: reader))"
        dump(reader, to: &dumped)
        #expect(!dumped.contains("made-up-key"))
    }

    // MARK: Helpers

    private func expectCouldNotRead(_ server: ScriptedOpenRouter, _ email: Email) async throws {
        guard case .couldNotRead(let reason) = try await server.reader().read(email) else {
            Issue.record("Expected it to need review")
            return
        }
        expectNoSecrets(reason)
    }

    private func expectNoSecrets(_ text: String?) {
        #expect(text?.isEmpty == false)
        #expect(text?.contains("SECRET") == false)
        #expect(text?.contains("made-up-key") == false)
    }
}
