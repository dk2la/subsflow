import Foundation
import SubsflowCore
import Testing

/// The Charges the core adds by itself, and what the owner does with them.
@Suite struct ChargeTests {
    private let clock = FakeClock("2027-01-10")
    private let storage = InMemoryStorage()
    private let core: Subsflow

    init() { core = clock.core(storage) }

    /// Such as `2027-01-31 850 EUR expected`, newest first.
    private func history(_ id: SubsflowCore.Subscription.ID) async throws -> [String] {
        try await core.charges().of(id).map { "\($0.day) \($0.amount.amount) \($0.amount.currency) \($0.status)" }
    }

    @Test func aRenewalDateThatPassedAddsAnExpectedCharge() async throws {
        let id = try await core.add(.sample(price: Money(850, "EUR"), next: "2027-01-31")).id

        clock.set("2027-01-31")
        #expect(try await history(id) == [])

        clock.set("2027-02-01")
        #expect(try await history(id) == ["2027-01-31 850 EUR expected"])
        #expect(try await core.subscriptions()[id]?.details.renewal.next == .on("2027-02-28"))
    }

    @Test func everyRenewalMissedWhileTheAppWasClosedIsCountedOnce() async throws {
        let id = try await core.add(.sample(price: Money(850, "EUR"), next: "2027-01-31")).id

        clock.set("2027-05-10")
        let expected = [
            "2027-04-30 850 EUR expected", "2027-03-31 850 EUR expected", "2027-02-28 850 EUR expected",
            "2027-01-31 850 EUR expected",
        ]
        #expect(try await history(id) == expected)
        #expect(try await history(id) == expected)
        #expect(try await clock.core(storage).charges().of(id).count == 4)
        #expect(try await core.subscriptions()[id]?.details.renewal.next == .on("2027-05-31"))
    }

    /// Screens, widgets and background work may all ask at the same moment.
    @Test func askingSeveralTimesAtOnceCountsARenewalOnce() async throws {
        let id = try await core.add(.sample(next: "2027-01-31")).id
        clock.set("2027-04-10")
        try await withThrowingTaskGroup { group in
            for _ in 0..<20 { group.addTask { _ = try await core.charges() } }
            try await group.waitForAll()
        }
        #expect(try await history(id).count == 3)
        #expect(try await core.subscriptions()[id]?.details.renewal.next == .on("2027-04-30"))
    }

    @Test func aTrialIsFirstChargedWhenItConverts() async throws {
        let id = try await core.add(.sample(price: Money(12, "EUR"), next: "2027-01-20"), state: .trial).id
        clock.set("2027-02-21")
        #expect(try await history(id) == ["2027-02-20 12 EUR expected", "2027-01-20 12 EUR expected"])
    }

    @Test(arguments: [SubscriptionState.cancelled, .ended])
    func nothingIsExpectedOnceASubscriptionNoLongerRenews(state: SubscriptionState) async throws {
        let id = try await core.add(.sample(next: "2027-01-31")).id
        try await core.changeState(of: id, to: state)
        clock.set("2027-06-15")
        #expect(try await history(id) == [])
    }

    @Test func nothingIsExpectedForTheTimeASubscriptionHadEnded() async throws {
        let id = try await core.add(.sample(price: Money(850, "EUR"), next: "2027-01-31")).id
        try await core.changeState(of: id, to: .cancelled)
        clock.set("2027-06-15")
        try await core.changeState(of: id, to: .active)
        #expect(try await history(id) == [])

        clock.set("2027-07-01")
        #expect(try await history(id) == ["2027-06-30 850 EUR expected"])
    }

    @Test func aNewPriceDoesNotChangeRenewalsThatAlreadyPassed() async throws {
        let id = try await core.add(.sample(price: Money(850, "EUR"), next: "2027-01-31")).id
        clock.set("2027-02-05")
        try await core.edit(id, .sample(price: Money(900, "EUR"), next: "2027-02-28"))

        clock.set("2027-03-01")
        #expect(try await history(id) == ["2027-02-28 900 EUR expected", "2027-01-31 850 EUR expected"])
    }

    @Test func theOwnerCanConfirmAnExpectedCharge() async throws {
        let id = try await core.add(.sample(price: Money(850, "EUR"), next: "2027-01-31")).id
        clock.set("2027-03-01")
        let january = try #require(try await core.charges().of(id).last)

        try await core.confirmCharge(january.id)

        #expect(try await history(id) == ["2027-02-28 850 EUR expected", "2027-01-31 850 EUR confirmed"])
        clock.set("2027-04-01")
        #expect(try await history(id).last == "2027-01-31 850 EUR confirmed")
    }

    @Test func confirmingAChargeThatIsGoneIsAnError() async throws {
        await #expect(throws: ChargeError.notFound) { try await core.confirmCharge("gone") }
        #expect(try await core.charges() == ChargeHistory())
    }

    /// Such as from a Receipt that arrived on the day.
    @Test func aRenewalWithAConfirmedChargeGetsNoExpectedOne() async throws {
        let id = try await core.add(.sample(price: Money(850, "EUR"), next: "2027-01-31")).id
        try await storage.save(
            Charge(
                id: Charge.renewalID(of: id, on: .on("2027-01-31")), itemID: id, day: .on("2027-01-30"),
                amount: Money(860, "EUR"), status: .confirmed))

        clock.set("2027-02-01")

        #expect(try await history(id) == ["2027-01-30 860 EUR confirmed"])
        #expect(try await core.subscriptions()[id]?.details.renewal.next == .on("2027-02-28"))
    }

    @Test func eachSubscriptionHasItsOwnCharges() async throws {
        let rent = try await core.add(.sample("Rent", price: Money(850, "EUR"), next: "2027-01-31")).id
        let slate = try await core.add(.sample("Slate", price: Money(96, "USD"), next: "2027-01-31")).id
        clock.set("2027-02-01")
        #expect(try await history(rent) == ["2027-01-31 850 EUR expected"])
        #expect(try await history(slate) == ["2027-01-31 96 USD expected"])
    }
}
