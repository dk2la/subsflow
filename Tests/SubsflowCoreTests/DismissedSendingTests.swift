import Foundation
import SubsflowCore
import Testing

/// OpenRouter never gets a Receipt the owner has dealt with, and its answer never replaces what the owner did.
@Suite struct DismissedSendingTests {
    private let address = "owner@example.com"
    private let id = GmailMessageID(1)

    private func owner() async throws -> (OpenRouterOwner, UnreadableReceipt) {
        let owner = try await OpenRouterOwner()
        try await owner.scan()
        try await owner.setUpOpenRouter()
        owner.gmail.forgetOpened()
        return (owner, try #require(try await owner.core.unreadableReceipts().first))
    }

    @Test func aDismissedReceiptIsNotSent() async throws {
        let (owner, receipt) = try await owner()
        let dismissal = try await owner.core.dismiss(receipt)

        await #expect(throws: SendingError.notUnreadable) { try await owner.core.readWithOpenRouter(id, in: address) }
        try await owner.core.sendUnreadableToOpenRouter(automatically: true)
        try await owner.scan()

        #expect(owner.openRouter.receivedIDs.isEmpty)
        #expect(owner.gmail.openedIDs.isEmpty)
        #expect(try await owner.core.findings().isEmpty)

        try await owner.core.undo(dismissal)
        try await owner.core.readWithOpenRouter(id, in: address)
        #expect(try await owner.core.findings().count == 1)
    }

    @Test func aReceiptDismissedWhileItIsReadDoesNotComeBack() async throws {
        let (owner, receipt) = try await owner()
        let core = owner.core
        owner.openRouter.reader.beforeAnswering { try await core.dismiss(receipt) }

        await #expect(throws: SendingError.notUnreadable) { try await core.readWithOpenRouter(id, in: address) }

        #expect(try await core.findings().isEmpty)
        #expect(try await core.unreadableReceipts().isEmpty)
    }

    @Test func aReceiptFilledInWhileItIsReadStaysAsTheOwnerFilledItIn() async throws {
        let (owner, receipt) = try await owner()
        let core = owner.core
        owner.openRouter.reader.beforeAnswering {
            try await core.confirm(receipt, as: .sample("Films", price: Money(99, "THB")))
        }

        await #expect(throws: SendingError.notUnreadable) { try await core.readWithOpenRouter(id, in: address) }

        #expect(try await core.findings().isEmpty)
        #expect(try await core.subscriptions().matching().map(\.details.name) == ["Films"])
    }
}
