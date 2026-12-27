import Foundation
import SubsflowCore
import Testing

@Suite struct SubscriptionTests {
    private let core = makeCore(FakeReader())

    @Test func anAddedSubscriptionIsListedWithItsDetails() async throws {
        let added = try await core.add(
            .sample("Rent", price: Money(850, "EUR"), every: .init(1, .month), next: "2027-01-31", category: .home))

        let list = try await core.subscriptions()
        #expect(list.matching().map(\.id) == [added.id])
        let details = try #require(list[added.id]).details
        #expect(details.name == "Rent")
        #expect(details.price == Money(850, "EUR"))
        #expect(details.renewal.interval == RenewalInterval(1, .month))
        #expect(details.renewal.next.description == "2027-01-31")
        #expect(details.category == .home)
    }

    @Test func everyDetailCanBeEdited() async throws {
        let added = try await core.add(.sample("Rent"))
        let edited = SubscriptionDetails.sample(
            "Slate Boards", price: Money(96, "USD"), every: .init(6, .week), next: "2027-03-01", category: .work)

        try await core.edit(added.id, edited)

        let list = try await core.subscriptions()
        #expect(list.matching().count == 1)
        #expect(list[added.id]?.details == edited)
    }

    @Test func editingASubscriptionThatIsGoneIsAnError() async throws {
        await #expect(throws: SubscriptionError.notFound) { try await core.edit(UUID(), .sample()) }
        #expect(try await core.subscriptions().matching().isEmpty)
    }

    // MARK: What the owner enters

    @Test(arguments: [
        (SubscriptionDetails.sample("  "), SubscriptionDetails.Problem.name),
        (.sample(price: Money(0, "EUR")), .price),
        (.sample(price: Money(-5, "EUR")), .price),
        (.sample(every: .init(0, .month)), .interval),
        (.sample(every: .init(Int.max, .year)), .interval),
        (.sample(next: "2025-12-25"), .nextRenewal),
    ])
    func detailsThatMakeNoSenseAreRefused(details: SubscriptionDetails, problem: SubscriptionDetails.Problem) async throws {
        let rent = try await core.add(.sample("Rent"))
        #expect(details.problems(today: .on("2026-12-26")) == [problem])

        await #expect(throws: SubscriptionError.invalid([problem])) { try await core.add(details) }
        await #expect(throws: SubscriptionError.invalid([problem])) { try await core.edit(rent.id, details) }

        #expect(try await core.subscriptions().matching() == [rent])
    }

    @Test func aRenewalDateUpToAYearAgoIsAccepted() async throws {
        try await core.add(.sample(every: .init(1, .year), next: "2025-12-26"))
        #expect(try await core.subscriptions().matching().first?.details.renewal.next == .on("2026-12-26"))
    }

    /// Such as the name of one that Ended years ago.
    @Test func anOldDateThatStaysTheSameDoesNotPreventAnEdit() async throws {
        let clock = FakeClock("2027-01-10")
        let core = clock.core()
        let id = try await core.add(.sample("Rent", next: "2027-01-31"), state: .cancelled).id
        clock.set("2029-01-10")
        try await core.edit(id, .sample("Flat", next: "2027-01-31"))
        #expect(try await core.subscriptions()[id]?.details.name == "Flat")
    }

    @Test func spacesAroundANameAreRemoved() async throws {
        let added = try await core.add(.sample(" Rent "))
        #expect(added.details.name == "Rent")
        try await core.edit(added.id, .sample("Flat rent\n"))
        #expect(try await core.subscriptions()[added.id]?.details.name == "Flat rent")
    }

    @Test(arguments: [("12.99", "12.99"), ("12,99", "12.99"), (" 850 ", "850"), ("1 299,50", "1299.5"), ("0.5", "0.5")])
    func anAmountCanBeTypedWithAPointOrAComma(text: String, amount: String) {
        #expect(Money.amount(typed: text) == Decimal(string: amount))
    }

    /// `1,299` could mean two very different prices, so it isn't guessed.
    @Test(arguments: ["", "abc", "1,299", "1.299,00", "12.", ".5", "-5", "1e3", "€5", "٣", "9999999999999"])
    func anUnclearAmountIsRefused(text: String) {
        #expect(Money.amount(typed: text) == nil)
    }

    @Test func pricesEnteredByHandAreInEuroOrDollars() {
        #expect(Money.currencies(keeping: nil) == ["EUR", "USD"])
        #expect(Money.currencies(keeping: "USD") == ["EUR", "USD"])
        #expect(Money.currencies(keeping: "THB") == ["EUR", "USD", "THB"])
    }

    @Test func todayIsTheOwnersOwnDay() {
        let lateOnNewYearsEve = Date(timeIntervalSince1970: 1_798_759_800)  // 31 December 2026, 23:30 UTC
        func today(_ zone: String) -> String {
            Subsflow(
                reader: FakeReader(), storage: InMemoryStorage(), now: { lateOnNewYearsEve },
                timeZone: { TimeZone(identifier: zone)! }
            ).today.description
        }
        #expect(today("UTC") == "2026-12-31")
        #expect(today("Asia/Bangkok") == "2027-01-01")
        #expect(today("America/New_York") == "2026-12-31")
    }
}
