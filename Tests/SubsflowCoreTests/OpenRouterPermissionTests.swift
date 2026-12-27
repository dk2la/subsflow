import Foundation
import SubsflowCore
import Testing

/// Which emails may reach OpenRouter.
@Suite struct OpenRouterPermissionTests {
    @Test func byDefaultNothingIsSent() async throws {
        let owner = try await OpenRouterOwner()
        #expect(await owner.core.readingSettings() == ReadingSettings(reader: .onDevice, model: nil, sendsUnreadable: false))

        try await owner.scan()

        #expect(owner.onDevice.seenIDs == [GmailMessageID(1)])
        #expect(owner.openRouter.receivedIDs.isEmpty)
        #expect(try await owner.core.unreadableReceipts().count == 1)
    }

    @Test func addingAKeyAndAModelSendsNothing() async throws {
        let owner = try await OpenRouterOwner()
        try await owner.setUpOpenRouter()
        _ = try await owner.core.openRouterModels()

        try await owner.scan()

        #expect(await owner.core.readingSettings().reader == .onDevice)
        #expect(owner.openRouter.receivedIDs.isEmpty)
    }

    @Test func theChosenReaderReadsEveryReceiptWithTheChosenModel() async throws {
        // On-device reading isn't available here, which doesn't matter.
        let owner = try await OpenRouterOwner(
            [thaiReceipt, message(2)], onDevice: FakeReader(notReady: .notReady("Turn on Apple Intelligence.")))
        try await owner.setUpOpenRouter()
        try await owner.core.chooseReader(.openRouter)

        try await owner.core.checkReader()
        try await owner.scan()

        #expect(Set(owner.openRouter.receivedIDs.map(\.value)) == [1, 2])
        #expect(Set(owner.openRouter.askedModels) == ["example/small"])
        #expect(owner.onDevice.seenIDs.isEmpty)
        #expect(try await owner.core.findings().map(\.receipts.count) == [2])
    }

    @Test func afterSwitchingBackNothingIsSent() async throws {
        let owner = try await OpenRouterOwner()
        try await owner.setUpOpenRouter()
        try await owner.core.chooseReader(.openRouter)
        try await owner.core.chooseReader(.onDevice)

        try await owner.scan()

        #expect(owner.onDevice.seenIDs == [GmailMessageID(1)])
        #expect(owner.openRouter.receivedIDs.isEmpty)
    }

    @Test func switchingBackDuringAScanSendsNothingMore() async throws {
        let owner = try await OpenRouterOwner([thaiReceipt, message(2, daysAgo: 2), message(3, daysAgo: 3)])
        try await owner.setUpOpenRouter()
        try await owner.core.chooseReader(.openRouter)
        let core = owner.core
        owner.openRouter.reader.beforeAnswering { try? await core.chooseReader(.onDevice) }

        try await owner.scan()

        #expect(owner.openRouter.receivedIDs == [GmailMessageID(1)])
        #expect(owner.onDevice.seenIDs == [GmailMessageID(2), GmailMessageID(3)])
    }

    @Test(arguments: [true, false])
    func anEmailTheFilterRejectedIsNeverSent(automatically: Bool) async throws {
        let owner = try await OpenRouterOwner([
            message(2, from: "Sam <sam@friends.example>", "Lunch on Friday?", text: "Lunch for €9.99"),
            message(3, from: "Streamly <hi@streamly.example>", "Welcome to Premium", text: "No amount here"),
        ])
        try await owner.setUpOpenRouter()
        if automatically {
            try await owner.core.sendUnreadableToOpenRouter(automatically: true)
        } else {
            try await owner.core.chooseReader(.openRouter)
        }

        #expect(try await owner.scan().rejected.count == 2)
        for id in [GmailMessageID(2), GmailMessageID(3)] {
            await #expect(throws: SendingError.notUnreadable) {
                try await owner.core.readWithOpenRouter(id, in: "owner@example.com")
            }
        }
        #expect(owner.openRouter.receivedIDs.isEmpty)
    }

    /// Such as one recorded by a version of the app with another filter.
    @Test func anUnreadableEmailThatDoesNotLookLikeAReceiptIsNotSent() async throws {
        let owner = try await OpenRouterOwner()
        try await owner.setUpOpenRouter()
        try await owner.scan()
        var receipt = try #require(try await owner.core.unreadableReceipts().first)
        (receipt.sender, receipt.subject) = ("Sam <sam@friends.example>", "Lunch?")
        try await owner.storage.save(
            ScannedEmail(mailbox: receipt.mailbox, emailID: receipt.emailID, outcome: .unreadable(receipt)))
        owner.gmail.forgetOpened()

        await #expect(throws: SendingError.notAReceipt) {
            try await owner.core.readWithOpenRouter(GmailMessageID(1), in: "owner@example.com")
        }
        #expect(owner.openRouter.receivedIDs.isEmpty)
        #expect(owner.gmail.openedIDs.isEmpty)
    }

    // MARK: Setting it up

    @Test func openRouterCannotBeTurnedOnWithoutAKeyAndAModel() async throws {
        let owner = try await OpenRouterOwner()
        await #expect(throws: ReceiptReaderError.self) { try await owner.core.chooseReader(.openRouter) }
        try await owner.core.saveOpenRouterKey(FakeOpenRouter.key)
        await #expect(throws: ReceiptReaderError.self) { try await owner.core.chooseReader(.openRouter) }
        await #expect(throws: ReceiptReaderError.self) {
            try await owner.core.sendUnreadableToOpenRouter(automatically: true)
        }
        #expect(await owner.core.readingSettings() == ReadingSettings())
    }

    @Test func aKeyIsKeptWithTheOtherSecretsOnceOpenRouterAcceptsIt() async throws {
        let owner = try await OpenRouterOwner()
        await #expect(throws: FakeOpenRouter.refused) { try await owner.core.saveOpenRouterKey(Secret("wrong")) }
        #expect(await owner.secrets.secret(.openRouterKey) == nil)
        #expect(try await !owner.core.hasOpenRouterKey())

        try await owner.core.saveOpenRouterKey(FakeOpenRouter.key)

        #expect(await owner.secrets.secret(.openRouterKey)?.value == FakeOpenRouter.key.value)
        #expect(try await owner.core.hasOpenRouterKey())
        #expect(try await owner.core.openRouterModels().map(\.name) == ["Large", "Small"], "By name")
    }

    @Test func removingTheKeyGoesBackToReadingOnDevice() async throws {
        let owner = try await OpenRouterOwner()
        try await owner.setUpOpenRouter()
        try await owner.core.chooseReader(.openRouter)
        try await owner.core.sendUnreadableToOpenRouter(automatically: true)

        try await owner.core.removeOpenRouterKey()

        #expect(try await !owner.core.hasOpenRouterKey())
        #expect(await owner.core.readingSettings() == ReadingSettings(model: "example/small"))
    }

    /// Such as after it was removed on another device.
    @Test func aMissingKeyStopsAScanAndIsExplained() async throws {
        let owner = try await OpenRouterOwner()
        try await owner.setUpOpenRouter()
        try await owner.core.chooseReader(.openRouter)
        await owner.secrets.remove(.openRouterKey)

        await #expect(throws: ReceiptReaderError.self) { try await owner.core.checkReader() }
        await #expect(throws: ReceiptReaderError.self) { try await owner.scan() }
        #expect(owner.onDevice.seenIDs.isEmpty)
        #expect(try await owner.core.unreadableReceipts().isEmpty)
    }
}
