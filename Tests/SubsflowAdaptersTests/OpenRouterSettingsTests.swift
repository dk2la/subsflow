import Foundation
import SubsflowCore
import Testing

@testable import SubsflowAdapters

/// Checking a key, listing models, and keeping the settings on the device.
@Suite struct OpenRouterSettingsTests {
    private let key = Secret(ScriptedOpenRouter.key)

    @Test func aKeyIsCheckedWithoutAModelOrAnEmail() async throws {
        let server = ScriptedOpenRouter()
        try await server.service().check(key)
        #expect(server.requests.map { $0.url!.path } == ["/api/v1/key"])
        #expect(server.requests.allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
    }

    @Test(arguments: [
        ScriptedOpenRouter(key: [.failure(401)]),
        ScriptedOpenRouter(key: [.init(body: #"{"data":{"is_management_key":true}}"#)]),
        ScriptedOpenRouter(key: [.init(error: URLError(.notConnectedToInternet))]),
    ])
    func aKeyThatCannotWorkIsRefusedWithAReason(server: ScriptedOpenRouter) async throws {
        let error = await #expect(throws: ReceiptReaderError.self) { try await server.service().check(key) }
        #expect(error?.localizedDescription.isEmpty == false)
        #expect(error?.localizedDescription.contains("SECRET") == false)
    }

    /// What was pasted could be another service's password.
    @Test func somethingThatIsNotAKeyIsNeverSent() async throws {
        let server = ScriptedOpenRouter()
        await #expect(throws: ReceiptReaderError.self) { try await server.service().check(Secret("abcd efgh ijkl")) }
        #expect(server.requests.isEmpty)
    }

    @Test func onlyModelsThatCanReadReceiptsAreListed() async throws {
        let server = ScriptedOpenRouter(models: [
            .init(
                body: """
                    {"data":[
                    {"id":"example/reader-1","name":"Example: Reader 1","supported_parameters":["max_tokens","structured_outputs"]},
                    {"id":"example/chatter","name":"Example: Chatter","supported_parameters":["max_tokens"]},
                    {"id":"example/no-details","name":"Example: No details"}
                    ]}
                    """)
        ])
        #expect(
            try await server.service().models(for: key) == [
                OpenRouterModel(id: "example/reader-1", name: "Example: Reader 1")
            ])
        // The list that follows the privacy settings of the owner's account.
        #expect(server.requests.map { $0.url!.path } == ["/api/v1/models/user"])
        #expect(server.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer \(ScriptedOpenRouter.key)")
    }

    @Test(arguments: [ScriptedOpenRouter.Reply.failure(401), .failure(400), .init(body: "<html>")])
    func aListThatCannotBeLoadedIsExplained(reply: ScriptedOpenRouter.Reply) async throws {
        let error = await #expect(throws: ReceiptReaderError.self) {
            try await ScriptedOpenRouter(models: [reply]).service().models(for: key)
        }
        // There is no email yet.
        #expect(error?.localizedDescription.contains("this email") == false)
    }

    // MARK: On the device

    @Test func settingsAreKeptOnTheDevice() async throws {
        let name = "subsflow-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(DeviceReadingSettings(suiteName: name).readingSettings() == ReadingSettings())

        let chosen = ReadingSettings(reader: .openRouter, model: "example/reader-1", sendsUnreadable: true)
        DeviceReadingSettings(suiteName: name).save(chosen)
        #expect(DeviceReadingSettings(suiteName: name).readingSettings() == chosen)

        DeviceReadingSettings(suiteName: name).save(ReadingSettings())
        #expect(DeviceReadingSettings(suiteName: name).readingSettings() == ReadingSettings())
    }

    /// Such as a reader that only a newer version of the app knows.
    @Test func settingsThatCannotBeUnderstoodSendNothing() async throws {
        let name = "subsflow-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("somethingNew", forKey: "receiptReader")
        defaults.set(["a"], forKey: "unreadableReceiptsGoToOpenRouter")
        #expect(DeviceReadingSettings(suiteName: name).readingSettings() == ReadingSettings())
    }
}
