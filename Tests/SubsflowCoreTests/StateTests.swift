import Foundation
import SubsflowCore
import Testing

/// Where a Subscription stands, as the days pass and the owner records changes.
@Suite struct StateTests {
    private let clock = FakeClock("2027-01-10")
    private let core: Subsflow

    init() { core = clock.core() }

    private func current(_ id: SubsflowCore.Subscription.ID) async throws -> SubsflowCore.Subscription {
        try #require(try await core.subscriptions()[id])
    }

    @Test func aTrialBecomesActiveAtItsRegularPriceOnceItsEndDateHasPassed() async throws {
        let id = try await core.add(.sample(price: Money(12, "EUR"), next: "2027-01-20"), state: .trial).id

        clock.set("2027-01-20")
        #expect(try await current(id).state == .trial)
        #expect(try await current(id).details.renewal.next == .on("2027-01-20"))

        clock.set("2027-01-21")
        #expect(try await current(id).state == .active)
        #expect(try await current(id).details.price == Money(12, "EUR"))
        #expect(try await current(id).details.renewal.next == .on("2027-02-20"))
    }

    @Test(arguments: [SubscriptionState.trial, .active])
    func aCancelledSubscriptionStaysUsableUntilItsPaidPeriodFinishes(from state: SubscriptionState) async throws {
        let id = try await core.add(.sample(next: "2027-01-20"), state: state).id
        try await core.changeState(of: id, to: .cancelled)

        clock.set("2027-01-20")
        #expect(try await current(id).state == .cancelled)

        clock.set("2027-01-21")
        #expect(try await current(id).state == .ended)
        #expect(try await current(id).details.renewal.next == .on("2027-01-20"))
    }

    /// The app may not have been opened since the last renewal.
    @Test func cancellingLateKeepsThePeriodThatHasSinceStarted() async throws {
        let id = try await core.add(.sample(next: "2027-01-20")).id

        clock.set("2027-02-05")
        try await core.changeState(of: id, to: .cancelled)

        #expect(try await current(id).state == .cancelled)
        #expect(try await current(id).details.renewal.next == .on("2027-02-20"))
    }

    @Test func aSubscriptionTheOwnerTakesUpAgainRenewsFromNowOn() async throws {
        let id = try await core.add(.sample(next: "2027-01-31")).id
        try await core.changeState(of: id, to: .cancelled)

        clock.set("2027-06-15")
        #expect(try await current(id).state == .ended)
        try await core.changeState(of: id, to: .active)

        #expect(try await current(id).state == .active)
        #expect(try await current(id).details.renewal.next == .on("2027-06-30"))
    }

    @Test func aMistakenChangeCanBeTakenBack() async throws {
        let added = try await core.add(.sample(next: "2027-01-31"), state: .trial)
        for state in [SubscriptionState.cancelled, .ended, .trial] {
            try await core.changeState(of: added.id, to: state)
        }
        #expect(try await current(added.id) == added)
    }

    @Test func editingDetailsKeepsTheState() async throws {
        let id = try await core.add(.sample(next: "2027-01-31"), state: .trial).id
        try await core.edit(id, .sample("Flat", next: "2027-02-10"))
        #expect(try await current(id).state == .trial)
        #expect(try await current(id).details.renewal.next == .on("2027-02-10"))
    }

    @Test func changingTheStateOfASubscriptionThatIsGoneIsAnError() async throws {
        await #expect(throws: SubscriptionError.notFound) { try await core.changeState(of: UUID(), to: .ended) }
    }

    @Test func theOwnerCanChangeToAnyStateThatStillMakesSense() {
        #expect(SubscriptionState.trial.changes == [.active, .cancelled, .ended])
        #expect(SubscriptionState.active.changes == [.trial, .cancelled, .ended])
        #expect(SubscriptionState.cancelled.changes == [.trial, .active, .ended])
        #expect(SubscriptionState.ended.changes == [.trial, .active])
    }
}
