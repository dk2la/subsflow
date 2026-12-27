import Foundation
import SubsflowCore
import Testing

/// How Receipts that the owner filled in or corrected count for a tracked item. Today is 26 December 2026 at first.
@Suite struct CorrectedUpdateTests {
    private let mail = FakeMail()

    private func confirm(
        _ details: SubscriptionDetails = .streamly(), state: SubscriptionState = .active
    ) async throws -> UUID {
        let core = mail.core
        let finding = try #require(try await core.findings().first)
        return try await core.confirm(finding.id, as: details, state: state).id
    }

    private func current(_ id: UUID) async throws -> SubsflowCore.Subscription {
        try #require(try await mail.core.subscriptions()[id])
    }

    // MARK: Filled in for a tracked item

    /// The renewal is expected on the 5th.
    @Test(arguments: ["2027-01-03", "2027-01-05", "2027-01-08"])
    func aFilledInReceiptConfirmsTheRenewalNearby(day: String) async throws {
        try await mail.receive(.receipt("2026-12-05"))
        let id = try await confirm()
        let receipt = try await mail.receiveUnreadable(day)
        mail.clock.set("2027-01-10")
        let core = mail.core
        let before = ["2027-01-05 9.99 EUR expected", "2026-12-05 9.99 EUR confirmed"]
        #expect(try await mail.history(id) == before)

        #expect(try await core.confirm(receipt, as: .streamly(next: "2027-02-03")) == id)

        #expect(try await mail.history(id) == ["\(day) 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        #expect(try await current(id).details.renewal.next == .on("2027-02-05"))
        #expect(try await core.findings().isEmpty)

        #expect(try await core.undo() == UndoableChange(.filledInReceipt, [id]))
        #expect(try await mail.history(id) == before)
        #expect(try await core.unreadableReceipts() == [receipt])
    }

    /// The owner's edit saved the expected Charge, and undoing must leave it.
    @Test func aFilledInReceiptJoinsAnExpectedChargeThatWasSaved() async throws {
        try await mail.receive(.receipt("2026-12-05"))
        let id = try await confirm()
        let receipt = try await mail.receiveUnreadable("2027-01-03")
        mail.clock.set("2027-01-10")
        let core = mail.core
        try await core.edit(id, .streamly(10, next: "2027-02-05"))
        try await core.confirm(receipt, as: .streamly(11, next: "2027-02-03"))
        #expect(try await mail.history(id) == ["2027-01-03 11 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        #expect(try await current(id).details.price == Money(10, "EUR"), "The owner decided it later")
        try await core.undo()
        #expect(try await mail.history(id) == ["2027-01-05 9.99 EUR expected", "2026-12-05 9.99 EUR confirmed"])
    }

    @Test func aFilledInReceiptCountsForAUsageBasedServiceToo() async throws {
        try await mail.receive(.receipt("2026-12-05", 3, kind: .usageBased))
        let core = mail.core
        let finding = try #require(try await core.findings().first)
        let details = UsageBasedServiceDetails(name: "Streamly", category: .work)
        let id = try await core.confirm(finding.id, as: details).id
        let receipt = try await mail.receiveUnreadable("2027-01-03")
        mail.clock.set("2027-01-10")
        #expect(try await core.confirm(receipt, as: details, amount: Money(4, "EUR")) == id)
        #expect(try await mail.history(id) == ["2027-01-03 4 EUR confirmed", "2026-12-05 3 EUR confirmed"])
        try await core.undo()
        #expect(try await mail.history(id) == ["2026-12-05 3 EUR confirmed"])
    }

    // MARK: Corrected while confirming

    /// The reader takes baht for euros every time.
    @Test func aCorrectedPriceStaysWhenTheReaderMakesTheSameMistake() async throws {
        try await mail.receive(.receipt("2026-12-05", 349))
        var details = SubscriptionDetails.streamly()
        details.price = Money(349, "THB")
        let id = try await confirm(details)
        mail.clock.set("2027-01-06")
        try await mail.receive(.receipt("2027-01-05", 349))
        #expect(try await current(id).details.price == Money(349, "THB"))
        #expect(try await mail.core.notices().isEmpty)
        #expect(try await mail.history(id).last == "2026-12-05 349 THB confirmed")

        mail.clock.set("2027-02-06")
        try await mail.receive(.receipt("2027-02-05", 399))
        #expect(try await current(id).details.price == Money(399, "EUR"))
        #expect(try await mail.core.notices().count == 1)
    }

    @Test func aSecondEmailAboutACorrectedChargeKeepsItsAmount() async throws {
        try await mail.receive(.receipt("2026-12-05", 349))
        var details = SubscriptionDetails.streamly()
        details.price = Money(349, "THB")
        let id = try await confirm(details)
        try await mail.receive(.receipt("2026-12-06", 349))
        #expect(try await mail.history(id) == ["2026-12-06 349 THB confirmed"])
    }

    @Test func aReceiptCorrectedToATrialConvertsWithTheNextOne() async throws {
        try await mail.receive(.receipt("2026-11-26", 0.5), .receipt("2026-12-26"))
        let id = try await confirm(.streamly(next: "2027-01-02"), state: .trial)
        #expect(try await mail.history(id).isEmpty)
        #expect(try await current(id).state == .trial)
        mail.clock.set("2027-01-03")
        try await mail.receive(.receipt("2027-01-02"))
        #expect(try await current(id).state == .active)
        #expect(try await mail.history(id) == ["2027-01-02 9.99 EUR confirmed"])
    }
}
