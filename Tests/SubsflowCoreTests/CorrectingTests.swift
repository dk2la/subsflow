import Foundation
import SubsflowCore
import Testing

/// Correcting a Finding while confirming it, and filling in a Receipt that couldn't be read. Today is 26 December 2026.
@Suite struct CorrectingTests {
    private let storage = InMemoryStorage()

    private func core(_ answers: [String: ReadingResult] = [:]) -> Subsflow {
        Subsflow(
            reader: FakeReader(
                .items([.streamly()]),
                bySubject: answers.merging(["Unclear receipt": .couldNotRead(reason: "Unclear.")]) { $1 }),
            storage: storage, now: { now }, timeZone: { .gmt })
    }

    private func scan(_ core: Subsflow, _ messages: FakeMailbox.Message...) async throws {
        try await core.scan(FakeMailbox(messages), .last(days: 100))
    }

    /// Such as `2026-12-05 9.99 EUR confirmed`, newest first.
    private func history(_ core: Subsflow, _ id: UUID) async throws -> [String] {
        try await core.charges().of(id).map { "\($0.day) \($0.amount.amount) \($0.amount.currency) \($0.status)" }
    }

    private func usage(_ service: String = "Streamly", price: Money? = Money(3, "USD")) -> ReadingResult {
        .items([ReceiptItem(service: service, kind: .usageBased, price: price)])
    }

    // MARK: Correcting a Finding

    @Test func laterReceiptsStillMatchARenamedSubscription() async throws {
        let core = core()
        try await scan(core, message(1, daysAgo: 31))
        let finding = try #require(try await core.findings().first)
        try await core.confirm(finding.id, as: .sample("Films for the family", next: "2026-12-26"))

        try await scan(core, message(2))

        #expect(try await core.findings().isEmpty)
        #expect(try await core.subscriptions().matching().map(\.source?.findingID) == [finding.id])
    }

    @Test func aFindingCanBeConfirmedAsTheOtherKind() async throws {
        let core = core(["Usage receipt": usage("Nimbus")])
        try await scan(core, message(1), message(2, "Usage receipt"))
        let findings = try await core.findings()
        #expect(findings.map(\.service) == ["Nimbus", "Streamly"])

        let subscription = try await core.confirm(findings[0].id, as: .sample("Nimbus", price: Money(3, "USD")))
        let service = try await core.confirm(
            findings[1].id, as: UsageBasedServiceDetails(name: "Streamly", category: .home))

        #expect(try await history(core, subscription.id) == ["2026-12-25 3 USD confirmed"])
        #expect(try await history(core, service.id) == ["2026-12-25 9.99 EUR confirmed"])
        try await scan(core, message(3), message(4, "Usage receipt"))
        #expect(try await core.findings().isEmpty)
    }

    /// The Receipt was misread, so its Charge is corrected too. Those of older Receipts stay as they were read.
    @Test func aCorrectedPriceCountsForTheNewestReceipt() async throws {
        let core = core(["Older receipt": .items([.streamly(price: 8.99)])])
        try await scan(core, message(1), message(2, "Older receipt", daysAgo: 31))
        let finding = try #require(try await core.findings().first)
        let added = try await core.confirm(finding.id, as: .sample(price: Money(349, "THB")))
        #expect(
            try await history(core, added.id) == ["2026-12-25 349 THB confirmed", "2026-11-25 8.99 EUR confirmed"])
    }

    @Test func aPriceTheReceiptLeavesOutIsFilledIn() async throws {
        let core = core(["No price": .items([ReceiptItem(service: "Streamly", kind: .subscription)])])
        try await scan(core, message(1, "No price"))
        let finding = try #require(try await core.findings().first)
        let added = try await core.confirm(finding.id, as: .sample(price: Money(5, "EUR")))
        #expect(try await history(core, added.id) == ["2026-12-25 5 EUR confirmed"])
    }

    @Test func correctingToATrialLeavesNoCharge() async throws {
        let core = core()
        try await scan(core, message(1))
        let finding = try #require(try await core.findings().first)
        let added = try await core.confirm(finding.id, as: .sample(next: "2027-01-08"), state: .trial)
        #expect(added.state == .trial)
        #expect(added.details.renewal.next == .on("2027-01-08"))
        #expect(try await history(core, added.id) == [])
    }

    @Test func theAmountOfAUsageBasedServiceCanBeCorrected() async throws {
        let core = core(["Usage receipt": usage(price: nil)])
        try await scan(core, message(1, "Usage receipt"))
        let finding = try #require(try await core.findings().first)
        let details = UsageBasedServiceDetails(name: "Streamly", category: .work)
        await #expect(throws: ChargeError.invalid([.amount])) {
            try await core.confirm(finding.id, as: details, amount: Money(0, "EUR"))
        }
        let added = try await core.confirm(finding.id, as: details, amount: Money(12, "EUR"))
        #expect(try await history(core, added.id) == ["2026-12-25 12 EUR confirmed"])
    }

    /// Each amount is a different one, unlike the price of a Subscription.
    @Test func anOlderAmountIsNotSuggestedForAUsageBasedService() async throws {
        let core = core(["Newer": usage(price: nil), "Older": usage()])
        try await scan(core, message(1, "Newer"), message(2, "Older", daysAgo: 31))
        #expect(core.details(of: try #require(try await core.findings().first)).price == nil)
    }

    // MARK: Filling in an unreadable Receipt

    private func unreadable(_ core: Subsflow) async throws -> UnreadableReceipt {
        try #require(try await core.unreadableReceipts().first)
    }

    @Test func anUnreadableReceiptIsConfirmedByHand() async throws {
        let core = core()
        try await scan(core, message(1, "Unclear receipt"))
        let receipt = try await unreadable(core)
        let suggested = core.details(of: receipt)
        #expect(suggested.name.isEmpty && suggested.price == nil && suggested.interval == nil)
        #expect(suggested.renewal(every: RenewalInterval(1, .month))?.next == .on("2027-01-25"))

        let id = try await core.confirm(receipt, as: .sample("Streamly", price: Money(349, "THB")))

        let tracked = try #require(try await core.subscriptions()[id])
        #expect(tracked.source?.mailbox == "owner@example.com")
        #expect(try await history(core, id) == ["2026-12-25 349 THB confirmed"])
        #expect(try await core.unreadableReceipts().isEmpty)
        await #expect(throws: FindingError.notFound) { try await core.confirm(receipt, as: .sample("Streamly")) }

        // A later one that can be read is for the same Subscription, and the filled in one isn't read again.
        try await scan(core, message(1, "Unclear receipt"), message(2, daysAgo: 0))
        #expect(try await core.findings().isEmpty)
        #expect(try await core.unreadableReceipts().isEmpty)
    }

    @Test func anUnreadableReceiptCanBeForAUsageBasedServiceOrATrial() async throws {
        let core = core()
        try await scan(core, message(1, "Unclear receipt"))
        let service = try await core.confirm(
            unreadable(core), as: UsageBasedServiceDetails(name: "Nimbus", category: .work), amount: Money(7, "USD"))
        #expect(try await core.usageBasedServices()[service]?.source?.mailbox == "owner@example.com")
        #expect(try await history(core, service) == ["2026-12-25 7 USD confirmed"])

        try await scan(core, message(2, "Unclear receipt"))
        let trial = try await core.confirm(unreadable(core), as: .sample("Streamly"), state: .trial)
        #expect(try await core.subscriptions()[trial]?.state == .trial)
        #expect(try await history(core, trial) == [])
    }

    @Test func wrongDetailsLeaveAnUnreadableReceiptInReview() async throws {
        let core = core()
        try await scan(core, message(1, "Unclear receipt"))
        let receipt = try await unreadable(core)
        await #expect(throws: SubscriptionError.invalid([.name])) { try await core.confirm(receipt, as: .sample(" ")) }
        await #expect(throws: ChargeError.invalid([.amount])) {
            try await core.confirm(
                receipt, as: UsageBasedServiceDetails(name: "Nimbus", category: .work), amount: Money(0, "USD"))
        }
        #expect(try await core.unreadableReceipts() == [receipt])
        #expect(try await core.findings().isEmpty)
    }

    @Test func aFilledInReceiptJoinsAFindingOfTheSameService() async throws {
        let core = core()
        try await scan(core, message(1), message(2, "Unclear receipt", daysAgo: 31))
        let id = try await core.confirm(unreadable(core), as: .sample("Streamly", price: Money(8, "EUR")))
        #expect(try await history(core, id) == ["2026-12-25 9.99 EUR confirmed", "2026-11-25 8 EUR confirmed"])
        #expect(try await core.findings().isEmpty)
    }

    /// The service is already tracked, so its details stay as the owner has them.
    @Test func aFilledInReceiptOfATrackedServiceAddsItsCharge() async throws {
        let core = core()
        try await scan(core, message(1), message(2, "Unclear receipt", daysAgo: 31))
        let finding = try #require(try await core.findings().first)
        let tracked = try await core.confirm(finding.id, as: .sample("Films", price: Money(9.99, "EUR")))

        let id = try await core.confirm(unreadable(core), as: .sample("Streamly", price: Money(8, "EUR")))

        #expect(id == tracked.id)
        #expect(try await core.subscriptions().matching() == [tracked])
        #expect(try await history(core, id) == ["2026-12-25 9.99 EUR confirmed", "2026-11-25 8 EUR confirmed"])
        #expect(try await core.unreadableReceipts().isEmpty)
    }

    @Test func aFilledInReceiptOlderThanADismissedOneIsTracked() async throws {
        let core = core()
        try await scan(core, message(1), message(2, "Unclear receipt", daysAgo: 31))
        try await core.dismiss(try #require(try await core.findings().first))
        let id = try await core.confirm(unreadable(core), as: .sample("Streamly", price: Money(8, "EUR")))
        #expect(try await history(core, id) == ["2026-11-25 8 EUR confirmed"])
    }

    @Test func undoingAFilledInReceiptBringsItBackAsUnreadable() async throws {
        let core = core()
        try await scan(core, message(1), message(2, "Unclear receipt", daysAgo: 31))
        let (receipt, findings) = (try await unreadable(core), try await core.findings())
        let id = try await core.confirm(receipt, as: .sample("Streamly", price: Money(8, "EUR")))

        #expect(try await core.undo() == UndoableChange(.filledInReceipt, [id]))

        #expect(try await core.unreadableReceipts() == [receipt])
        #expect(try await core.findings() == findings)
        #expect(try await core.subscriptions().count(in: nil) == 0)
        #expect(try await core.charges() == ChargeHistory())
        #expect(await core.undoable == nil)
    }

    @Test func undoingAFilledInReceiptOfATrackedServiceTakesBackOnlyItsCharge() async throws {
        let core = core()
        try await scan(core, message(1), message(2, "Unclear receipt", daysAgo: 31))
        let finding = try #require(try await core.findings().first)
        let tracked = try await core.confirm(finding.id, as: .sample("Films", price: Money(9.99, "EUR")))
        let receipt = try await unreadable(core)
        try await core.confirm(receipt, as: .sample("Streamly", price: Money(8, "EUR")))

        try await core.undo()

        #expect(try await core.unreadableReceipts() == [receipt])
        #expect(try await core.subscriptions().matching() == [tracked])
        #expect(try await history(core, tracked.id) == ["2026-12-25 9.99 EUR confirmed"])
    }

    // MARK: Currency and Category

    @Test(arguments: [
        ("THB", "THB"), (" thb ", "THB"), ("usd", "USD"), ("", nil), ("€", nil), ("EURO", nil), ("QQQ", nil),
    ] as [(String, String?)])
    func aCurrencyIsTypedAsItsCode(typed: String, code: String?) {
        #expect(Money.currency(typed: typed) == code)
    }

    @Test(arguments: [
        ("Netflix", .entertainment), ("ChatGPT Plus", .aiTools), ("Claude", .aiTools), ("OpenAI, LLC", .aiTools),
        ("GitHub Copilot", .aiTools), ("GitHub", .work), ("Google One", .work), ("Adobe Creative Cloud", .work),
        ("Rent", .home), ("City Water Utilities", .home), ("Sparrow Electricity GmbH", .home),
        ("Parenthood Films", .entertainment), ("Streamly", .entertainment), ("", .entertainment),
    ] as [(String, SubsflowCore.Category)])
    func aCategoryFollowsFromTheName(name: String, category: SubsflowCore.Category) {
        #expect(Category.suggested(for: name, kind: .subscription) == category)
    }

    @Test func anUnknownUsageBasedServiceIsForWork() {
        #expect(Category.suggested(for: "Nimbus", kind: .usageBased) == .work)
        #expect(Category.suggested(for: "Anthropic", kind: .usageBased) == .aiTools)
    }
}
