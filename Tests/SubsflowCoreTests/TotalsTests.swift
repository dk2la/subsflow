import Foundation
import SubsflowCore
import Testing

/// What the owner is committed to paying, and what Usage-based Services actually cost.
@Suite struct TotalsTests {
    private let clock = FakeClock("2027-01-10")
    private let core: Subsflow

    init() { core = clock.core() }

    private func totals(_ details: SubscriptionDetails...) async throws -> [CurrencyTotal] {
        for details in details { try await core.add(details) }
        return try await core.subscriptions().totals
    }

    private func money(_ amount: String, _ currency: String) -> Money { Money(Decimal(string: amount)!, currency) }

    @Test func thereIsNothingToPayWithoutSubscriptions() async throws {
        #expect(try await totals().isEmpty)
    }

    @Test func onlyActiveSubscriptionsAndTrialsCount() async throws {
        for (price, state) in zip([1, 20, 300, 4000], [SubscriptionState.active, .trial, .cancelled, .ended]) {
            try await core.add(.sample(price: Money(Decimal(price), "EUR")), state: state)
        }
        #expect(try await totals() == [CurrencyTotal(monthly: Money(21, "EUR"), yearly: Money(252, "EUR"))])
    }

    @Test func aYearlyPriceIsDividedByTwelve() async throws {
        let totals = try await totals(.sample(price: Money(96, "USD"), every: .init(1, .year)))
        #expect(totals == [CurrencyTotal(monthly: Money(8, "USD"), yearly: Money(96, "USD"))])
    }

    /// A year has 12 months, 52 weeks or 365 days.
    @Test(arguments: [
        (RenewalInterval(1, .month), "12", "144"),
        (.init(3, .month), "4", "48"),
        (.init(2, .year), "0.5", "6"),
        (.init(1, .week), "52", "624"),
        (.init(4, .week), "13", "156"),
        (.init(1, .day), "365", "4380"),
        (.init(30, .day), "12.17", "146"),
    ])
    func everyIntervalIsConverted(interval: RenewalInterval, monthly: String, yearly: String) async throws {
        let totals = try await totals(.sample(price: Money(12, "EUR"), every: interval))
        #expect(totals == [CurrencyTotal(monthly: money(monthly, "EUR"), yearly: money(yearly, "EUR"))])
    }

    @Test func eachCurrencyHasItsOwnTotal() async throws {
        let totals = try await totals(
            .sample(price: Money(6, "USD")), .sample(price: money("9.99", "EUR")), .sample(price: Money(850, "EUR")))
        #expect(
            totals == [
                CurrencyTotal(monthly: money("859.99", "EUR"), yearly: money("10319.88", "EUR")),
                CurrencyTotal(monthly: Money(6, "USD"), yearly: Money(72, "USD")),
            ])
    }

    /// Each of these is 8.333… per month, so three rounded ones would make 24.99.
    @Test func onlyTheTotalIsRounded() async throws {
        let yearly = SubscriptionDetails.sample(price: Money(100, "EUR"), every: .init(1, .year))
        #expect(
            try await totals(yearly, yearly, yearly)
                == [CurrencyTotal(monthly: Money(25, "EUR"), yearly: Money(300, "EUR"))])
    }

    /// Yen have no smaller unit and dinars have thousandths.
    @Test(arguments: [("EUR", "83.33"), ("JPY", "83"), ("KWD", "83.333")])
    func aTotalIsRoundedToWhatItsCurrencyHas(currency: String, monthly: String) async throws {
        let totals = try await totals(.sample(price: Money(1000, currency), every: .init(1, .year)))
        #expect(totals == [CurrencyTotal(monthly: money(monthly, currency), yearly: Money(1000, currency))])
    }

    // MARK: Usage

    private func addService(_ charges: (String, Money)...) async throws -> UsageBasedService.ID {
        let id = try await core.add(UsageBasedServiceDetails(name: "Nimbus Cloud", category: .work)).id
        for (day, amount) in charges { try await core.addCharge(ChargeDetails(amount: amount, day: .on(day)), to: id) }
        return id
    }

    @Test func spendingIsWhatWasChargedInTheMonth() async throws {
        clock.set("2027-02-01")
        let id = try await addService(
            ("2026-01-15", Money(1000, "EUR")), ("2026-12-31", Money(100, "EUR")), ("2027-01-01", money("4.5", "EUR")),
            ("2027-01-31", money("7.25", "EUR")), ("2027-02-01", Money(3, "EUR")))
        let charges = try await core.charges()

        #expect(charges.spent(on: [id], inMonthOf: .on("2027-01-10")) == [money("11.75", "EUR")])
        #expect(charges.spent(on: [id], inMonthOf: .on("2027-02-28")) == [Money(3, "EUR")])
        #expect(charges.spent(on: [id], inMonthOf: .on("2027-03-01")) == [])
    }

    @Test func spendingHasOneTotalPerCurrency() async throws {
        let cloud = try await addService(("2027-01-02", Money(5, "USD")), ("2027-01-03", Money(1500, "JPY")))
        let messages = try await addService(("2027-01-04", Money(7, "USD")))
        let other = try await addService(("2027-01-04", Money(9, "USD")))
        let charges = try await core.charges()

        #expect(
            charges.spent(on: [cloud, messages], inMonthOf: .on("2027-01-10")) == [Money(1500, "JPY"), Money(12, "USD")])
        #expect(charges.spent(on: [other], inMonthOf: .on("2027-01-10")) == [Money(9, "USD")])
    }

    /// An expected Charge is assumed, so it isn't actual spending.
    @Test func onlyConfirmedChargesAreSpending() async throws {
        let id = try await core.add(.sample(price: Money(12, "EUR"), next: "2027-01-11")).id
        clock.set("2027-01-12")
        let expected = try #require(try await core.charges().of(id).first)
        #expect(try await core.charges().spent(on: [id], inMonthOf: core.today) == [])

        try await core.confirmCharge(expected.id)
        #expect(try await core.charges().spent(on: [id], inMonthOf: core.today) == [Money(12, "EUR")])
    }

    @Test func usageDoesNotCountTowardsTheTotals() async throws {
        _ = try await addService(("2027-01-02", Money(5, "EUR")))
        #expect(
            try await totals(.sample(price: Money(10, "EUR")))
                == [CurrencyTotal(monthly: Money(10, "EUR"), yearly: Money(120, "EUR"))])
    }
}
