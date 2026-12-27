import Foundation
import SubsflowCore
import Testing

/// Sorting, filtering and searching.
@Suite struct SubscriptionListTests {
    private func list(_ details: SubscriptionDetails...) async throws -> SubscriptionList {
        let core = makeCore(FakeReader())
        for details in details { try await core.add(details) }
        return try await core.subscriptions()
    }

    private func names(_ subscriptions: [SubsflowCore.Subscription]) -> [String] { subscriptions.map(\.details.name) }

    @Test func theSoonestRenewalComesFirst() async throws {
        let list = try await list(
            .sample("Later", next: "2027-10-02"), .sample("Next year", next: "2028-01-01"),
            .sample("Soonest", next: "2027-02-28"), .sample("Soon", next: "2027-09-30"))

        #expect(names(list.matching()) == ["Soonest", "Soon", "Later", "Next year"])
    }

    /// So the next Charges are always at the top.
    @Test func whatNoLongerRenewsComesLast() async throws {
        let core = makeCore(FakeReader())
        try await core.add(.sample("Gone", next: "2027-01-01"), state: .ended)
        try await core.add(.sample("Usable for long", next: "2027-01-03"), state: .cancelled)
        try await core.add(.sample("Usable", next: "2027-01-02"), state: .cancelled)
        try await core.add(.sample("Active", next: "2027-02-02"))
        try await core.add(.sample("Trial", next: "2027-02-01"), state: .trial)

        #expect(
            names(try await core.subscriptions().matching())
                == ["Trial", "Active", "Usable", "Usable for long", "Gone"])
    }

    @Test func sameDayRenewalsAreInNameOrder() async throws {
        let list = try await list(.sample("Slate"), .sample("Fernway"), .sample("Quill"))
        #expect(names(list.matching()) == ["Fernway", "Quill", "Slate"])
    }

    @Test func canBeSortedByNameIgnoringCase() async throws {
        let list = try await list(
            .sample("slate", next: "2027-01-01"), .sample("Élan", next: "2027-01-02"),
            .sample("Fernway", next: "2027-01-03"), .sample("Quill 10", next: "2027-01-04"),
            .sample("Quill 9", next: "2027-01-05"))

        #expect(names(list.matching(.init(order: .name))) == ["Élan", "Fernway", "Quill 9", "Quill 10", "slate"])
    }

    @Test func canBeSortedByPriceWithTheMostExpensiveFirst() async throws {
        let list = try await list(
            .sample("Cheap", price: Money(2.99, "EUR")), .sample("Dear", price: Money(850, "EUR")),
            .sample("Middle", price: Money(34.5, "EUR")))

        #expect(names(list.matching(.init(order: .price))) == ["Dear", "Middle", "Cheap"])
    }

    @Test func sortingByPriceComparesWhatEachCostsPerMonth() async throws {
        let list = try await list(
            .sample("Yearly", price: Money(96, "USD"), every: .init(1, .year)),
            .sample("Monthly", price: Money(20, "USD")),
            .sample("Weekly", price: Money(6, "USD"), every: .init(1, .week)),
            .sample("Same as yearly", price: Money(8, "USD")))

        #expect(names(list.matching(.init(order: .price))) == ["Weekly", "Monthly", "Same as yearly", "Yearly"])
    }

    /// Amounts in different currencies can't be compared without converting them, and nothing is converted.
    @Test func sortingByPriceKeepsEachCurrencyTogether() async throws {
        let list = try await list(
            .sample("Euro low", price: Money(5, "EUR")), .sample("Dollar low", price: Money(6, "USD")),
            .sample("Euro high", price: Money(20, "EUR")), .sample("Dollar high", price: Money(96, "USD")))

        #expect(
            names(list.matching(.init(order: .price))) == ["Euro high", "Euro low", "Dollar high", "Dollar low"])
    }

    @Test func canBeFilteredByCategory() async throws {
        let list = try await list(
            .sample("Rent", category: .home), .sample("Quill", category: .aiTools),
            .sample("Fibre", category: .home), .sample("Slate", category: .work))

        #expect(names(list.matching(.init(category: .home))) == ["Fibre", "Rent"])
        #expect(names(list.matching(.init(category: .entertainment))) == [])
        #expect(list.count(in: .home) == 2)
        #expect(list.count(in: .entertainment) == 0)
        #expect(list.count(in: nil) == 4)
    }

    @Test(arguments: ["elan", "ÉLAN", " music ", "Élan Mus"])
    func canBeSearchedByPartOfTheName(search: String) async throws {
        let list = try await list(.sample("Élan Music"), .sample("Rent"))
        #expect(names(list.matching(.init(search: search))) == ["Élan Music"])
    }

    @Test func aBlankSearchFindsEverything() async throws {
        let list = try await list(.sample("Élan Music"), .sample("Rent"))
        #expect(names(list.matching(.init(search: "  "))).count == 2)
    }

    @Test func searchingStaysInsideTheChosenCategory() async throws {
        let list = try await list(
            .sample("Slate Boards", category: .work), .sample("Slate Films", category: .entertainment))
        #expect(names(list.matching(.init(category: .work, search: "slate"))) == ["Slate Boards"])
    }
}
