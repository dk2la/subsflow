import Foundation
import SubsflowCore
import Testing

/// Dismissing what waits for review, and what brings it back. Today is 26 December 2026.
@Suite struct DismissingTests {
    private let storage = InMemoryStorage()

    /// Emails 1 and 2 are from Streamly, 3 shows Streamly and Nimbus, and 4 can't be read.
    private func core() -> Subsflow {
        let nimbus = ReceiptItem(service: "Nimbus", kind: .usageBased, price: Money(3, "USD"))
        return makeCore(
            FakeReader(
                .items([.streamly()]),
                bySubject: [
                    "Receipt for two": .items([.streamly(), nimbus]), "Unclear receipt": .couldNotRead(reason: "Unclear."),
                ]), storage: storage)
    }

    private func scan(_ core: Subsflow, _ messages: FakeMailbox.Message..., days: Int = 60) async throws {
        try await core.scan(FakeMailbox(messages), .last(days: days))
    }

    private func dismissStreamly(_ core: Subsflow) async throws -> Dismissal {
        try await core.dismiss(try #require(try await core.findings().first { $0.service == "Streamly" }))
    }

    private func emails(_ core: Subsflow) async throws -> [UInt64] {
        try await core.findings().flatMap(\.receipts).map(\.emailID.value)
    }

    @Test func aDismissedFindingDoesNotReturnWithRepeatedScans() async throws {
        let core = core()
        try await scan(core, message(1), message(2, daysAgo: 31))
        _ = try await dismissStreamly(core)
        #expect(try await core.findings().isEmpty)

        for days in [7, 60, 60] { try await scan(core, message(1), message(2, daysAgo: 31), days: days) }

        #expect(try await core.findings().isEmpty)
        #expect(try await core.subscriptions().count(in: nil) == 0)
    }

    @Test func aNewReceiptMakesANewFindingWithoutTheDismissedOnes() async throws {
        let core = core()
        try await scan(core, message(2, daysAgo: 31))
        _ = try await dismissStreamly(core)

        try await scan(core, message(1, daysAgo: 1), message(2, daysAgo: 31))

        #expect(try await emails(core) == [1])
        let finding = try #require(try await core.findings().first)
        let added = try await core.confirm(finding.id, as: .sample("Streamly"))
        #expect(try await core.charges().of(added.id).count == 1)
    }

    /// A Scan further back shows nothing new about a service that was dismissed.
    @Test func anOlderReceiptFoundLaterDoesNotBringItBack() async throws {
        let core = core()
        try await scan(core, message(1))
        _ = try await dismissStreamly(core)
        try await scan(core, message(1), message(2, daysAgo: 31))
        #expect(try await core.findings().isEmpty)
    }

    /// The list on screen can be older than the last Scan.
    @Test func aReceiptTheOwnerHasNotSeenIsNotDismissed() async throws {
        let core = core()
        try await scan(core, message(2, daysAgo: 31))
        let seen = try #require(try await core.findings().first)
        try await scan(core, message(1))

        try await core.dismiss(seen)

        #expect(try await emails(core) == [1])
    }

    @Test func dismissingOneItemOfAReceiptKeepsTheOther() async throws {
        let core = core()
        try await scan(core, message(3, "Receipt for two"))
        _ = try await dismissStreamly(core)
        #expect(try await core.findings().map(\.service) == ["Nimbus"])
    }

    @Test func theSameServiceInAnotherMailboxStays() async throws {
        let core = core()
        for address in ["a@example.com", "b@example.com"] {
            try await core.scan(FakeMailbox([message(1)], address: address), .last(days: 30))
        }
        _ = try await dismissStreamly(core)
        #expect(try await core.findings().map(\.mailbox) == ["b@example.com"])
    }

    @Test func anUnreadableReceiptCanBeDismissed() async throws {
        let core = core()
        let unclear = message(4, "Unclear receipt")
        try await scan(core, unclear)
        let receipt = try #require(try await core.unreadableReceipts().first)

        let dismissal = try await core.dismiss(receipt)
        try await scan(core, unclear)
        #expect(try await core.unreadableReceipts().isEmpty)
        await #expect(throws: FindingError.notFound) { try await core.dismiss(receipt) }

        try await core.undo(dismissal)
        #expect(try await core.unreadableReceipts() == [receipt])
    }

    @Test func undoingBringsBackExactlyWhatWasDismissed() async throws {
        let core = core()
        try await scan(core, message(2, daysAgo: 31))
        _ = try await dismissStreamly(core)
        try await scan(core, message(1), message(3, "Receipt for two"))
        let before = try await core.findings()

        let dismissal = try await dismissStreamly(core)
        #expect(try await core.findings().map(\.service) == ["Nimbus"])
        try await core.undo(dismissal)

        #expect(try await core.findings() == before)
        #expect(try await emails(core).sorted() == [1, 3, 3])
    }

    @Test func aConfirmedFindingCannotBeDismissed() async throws {
        let core = core()
        try await scan(core, message(1))
        let finding = try #require(try await core.findings().first)
        try await core.confirm(finding.id, as: .sample("Streamly"))
        await #expect(throws: FindingError.notFound) { try await core.dismiss(finding) }
    }
}
