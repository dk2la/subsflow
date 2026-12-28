import Foundation
import SubsflowCore
import Testing

/// Receipts the on-device model couldn't read, sent to OpenRouter one by one or automatically.
@Suite struct SendingUnreadableTests {
    private let address = "owner@example.com"
    private let id = GmailMessageID(1)

    // MARK: One by one

    @Test func onlyTheChosenEmailIsDownloadedAndSent() async throws {
        let owner = try await OpenRouterOwner([thaiReceipt, message(2, "ใบเสร็จอีกใบ")])
        try await owner.scan()
        try await owner.setUpOpenRouter()
        owner.gmail.forgetOpened()

        let outcome = try await owner.core.readWithOpenRouter(id, in: address)

        #expect(owner.gmail.openedIDs == [id])
        #expect(owner.openRouter.receivedIDs == [id])
        #expect(owner.openRouter.reader.seenTexts == ["ชำระเงิน ฿99"])
        guard case .receipts(let receipts) = outcome else { return #expect(Bool(false), "It was read") }
        #expect(receipts.map(\.item) == [.streamly()])
        #expect(receipts.map(\.date) == [daysAgo(1)])
        #expect(try await owner.core.findings().flatMap(\.receipts) == receipts)
        #expect(try await owner.core.unreadableReceipts().map(\.emailID.value) == [2])
        #expect(await owner.core.readingSettings().reader == .onDevice, "Later Scans stay on the device")
    }

    @Test func aReceiptForAConfirmedItemUpdatesItWithoutAnotherReview() async throws {
        let owner = try await OpenRouterOwner([thaiReceipt, message(2, "ใบเสร็จอีกใบ", daysAgo: 29)])
        try await owner.scan()
        try await owner.setUpOpenRouter()
        try await owner.core.readWithOpenRouter(GmailMessageID(2), in: address)
        let finding = try #require(try await owner.core.findings().first)
        let tracked = try await owner.core.confirm(finding.id, as: .streamly(next: "2027-01-25"))
        #expect(try await owner.core.charges().of(tracked.id).count == 1)

        try await owner.core.readWithOpenRouter(id, in: address)

        #expect(try await owner.core.charges().of(tracked.id).map(\.day) == [.on("2026-12-25"), .on("2026-11-27")])
        #expect(try await owner.core.findings().isEmpty)
    }

    @Test func aReceiptForNothingOngoingLeavesTheList() async throws {
        let lamp = ReceiptItem(service: "Lamp Shop", kind: .oneTime, price: Money(40, "USD"))
        let owner = try await OpenRouterOwner(openRouter: FakeReader(.items([lamp])))
        try await owner.scan()
        try await owner.setUpOpenRouter()

        #expect(try await owner.core.readWithOpenRouter(id, in: address) == .receipts([]))

        #expect(try await owner.core.unreadableReceipts().isEmpty)
        #expect(try await owner.core.findings().isEmpty)
        #expect(try await owner.scan().alreadyScanned == 1)
    }

    @Test func aFailedRequestLeavesTheReceiptInTheList() async throws {
        let owner = try await OpenRouterOwner(openRouter: FakeReader(.items([.streamly()]), failOnCall: 1))
        try await owner.scan()
        try await owner.setUpOpenRouter()
        let before = try await owner.core.unreadableReceipts()

        let error = await #expect(throws: ReceiptReaderError.self) {
            try await owner.core.readWithOpenRouter(id, in: address)
        }
        #expect(error?.localizedDescription == "Stopped half-way.")
        #expect(try await owner.core.unreadableReceipts() == before)

        try await owner.core.readWithOpenRouter(id, in: address)
        #expect(try await owner.core.unreadableReceipts().isEmpty, "Trying again works")
    }

    @Test func aReceiptOpenRouterCannotReadStaysWithItsReason() async throws {
        let owner = try await OpenRouterOwner(openRouter: FakeReader(.couldNotRead(reason: "The model declined.")))
        try await owner.scan()
        try await owner.setUpOpenRouter()

        try await owner.core.readWithOpenRouter(id, in: address)

        let receipt = try #require(try await owner.core.unreadableReceipts().first)
        #expect(receipt.reason == "The model declined.")
        #expect(receipt.subject == "ใบเสร็จของคุณ")
    }

    @Test func withoutAKeyOrModelNothingIsDownloaded() async throws {
        let owner = try await OpenRouterOwner()
        try await owner.scan()
        owner.gmail.forgetOpened()
        await #expect(throws: ReceiptReaderError.self) { try await owner.core.readWithOpenRouter(id, in: address) }
        #expect(owner.gmail.openedIDs.isEmpty)
        #expect(try await owner.core.unreadableReceipts().count == 1)
    }

    @Test func anEmailThatIsGoneOrInADisconnectedMailboxStaysInTheList() async throws {
        let owner = try await OpenRouterOwner()
        try await owner.scan()
        try await owner.setUpOpenRouter()
        owner.gmail.set(address, [])
        await #expect(throws: SendingError.emailIsGone) { try await owner.core.readWithOpenRouter(id, in: address) }

        try await owner.core.disconnect(address)
        await #expect(throws: ScanError.notConnected) { try await owner.core.readWithOpenRouter(id, in: address) }
        #expect(try await owner.core.unreadableReceipts().count == 1)
    }

    // MARK: Automatically

    @Test func onlyWhatTheDeviceCannotReadIsSentAutomatically() async throws {
        let owner = try await OpenRouterOwner(
            [thaiReceipt, message(2)],
            onDevice: FakeReader(.items([.streamly()]), bySubject: ["ใบเสร็จของคุณ": thaiIsUnsupported]))
        try await owner.setUpOpenRouter()
        try await owner.core.sendUnreadableToOpenRouter(automatically: true)

        let report = try await owner.scan()

        #expect(owner.openRouter.receivedIDs == [id])
        #expect(report.unreadable.isEmpty)
        #expect(try await owner.core.findings().map(\.receipts.count) == [2])
    }

    @Test func turnedOffAgainNothingIsSentAutomatically() async throws {
        let owner = try await OpenRouterOwner()
        try await owner.setUpOpenRouter()
        try await owner.core.sendUnreadableToOpenRouter(automatically: true)
        try await owner.core.sendUnreadableToOpenRouter(automatically: false)
        try await owner.scan()
        #expect(owner.openRouter.receivedIDs.isEmpty)
    }

    /// The device can go on without OpenRouter, so the Scan does too. It doesn't ask again for every email.
    @Test func whenOpenRouterFailsTheScanGoesOnAndReceiptsWaitForReview() async throws {
        let owner = try await OpenRouterOwner(
            [thaiReceipt, message(2, "ใบเสร็จอีกใบ", daysAgo: 2), message(3, daysAgo: 3)],
            onDevice: FakeReader(thaiIsUnsupported, bySubject: ["Your receipt from Streamly": .items([.streamly()])]),
            openRouter: FakeReader(.items([.streamly()]), failOnCall: 1))
        try await owner.setUpOpenRouter()
        try await owner.core.sendUnreadableToOpenRouter(automatically: true)

        try await owner.scan()

        #expect(owner.openRouter.receivedIDs == [id])
        #expect(try await owner.core.findings().map(\.receipts.count) == [1])
        let reasons = try await owner.core.unreadableReceipts().map(\.reason)
        #expect(reasons.count == 2)
        #expect(reasons.allSatisfy { $0.contains("Thai isn't supported.") && $0.contains("Stopped half-way.") })
    }

    @Test func aMissingKeyDoesNotStopAnOnDeviceScan() async throws {
        let owner = try await OpenRouterOwner()
        try await owner.setUpOpenRouter()
        try await owner.core.sendUnreadableToOpenRouter(automatically: true)
        await owner.secrets.remove(.openRouterKey)
        try await owner.scan()
        #expect(try await owner.core.unreadableReceipts().count == 1)
    }

    /// Otherwise the email would be recorded as unreadable although nobody tried.
    @Test func stoppingAScanWhileSendingRecordsNothing() async throws {
        let owner = try await OpenRouterOwner()
        try await owner.setUpOpenRouter()
        try await owner.core.sendUnreadableToOpenRouter(automatically: true)
        owner.openRouter.reader.beforeAnswering { throw CancellationError() }
        await #expect(throws: CancellationError.self) { try await owner.scan() }
        #expect(try await owner.core.unreadableReceipts().isEmpty)
    }
}
