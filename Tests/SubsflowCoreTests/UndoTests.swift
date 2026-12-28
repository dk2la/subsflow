import Foundation
import SubsflowCore
import Testing

/// Taking back what the owner did, latest first.
@Suite struct UndoTests {
    private let clock = FakeClock("2027-01-10")
    private let core: Subsflow

    init() { core = clock.core() }

    private func current(_ id: SubsflowCore.Subscription.ID) async throws -> SubsflowCore.Subscription {
        try #require(try await core.subscriptions()[id])
    }

    @Test func undoingAnAddRemovesTheSubscriptionAndItsCharges() async throws {
        let kept = try await core.add(.sample("Rent"))
        let added = try await core.add(.sample("Mistake", next: "2026-11-20"))
        #expect(try await core.charges().of(added.id).count == 2)

        let undone = try await core.undo()

        #expect(undone == UndoableChange(.added, [added.id]))
        #expect(try await core.subscriptions().matching() == [kept])
        #expect(try await core.charges().of(added.id).isEmpty)
        await #expect(throws: SubscriptionError.notFound) { try await core.edit(added.id, .sample()) }
    }

    // MARK: Edits

    @Test func undoingAnEditBringsBackEveryDetail() async throws {
        let added = try await core.add(.sample("Rent", next: "2027-01-31"), state: .trial)
        try await core.edit(
            added.id,
            .sample("Slate Boards", price: Money(96, "USD"), every: .init(6, .week), next: "2027-03-01", category: .work))

        #expect(try await core.undo() == UndoableChange(.edited, [added.id]))

        #expect(try await current(added.id) == added)
    }

    /// The new date had already passed, so it led to Charges that never happened.
    @Test func undoingAnEditRemovesTheChargesItLedTo() async throws {
        let id = try await core.add(.sample(next: "2026-12-31")).id
        #expect(try await core.charges().of(id).map(\.day.description) == ["2026-12-31"])
        try await core.edit(id, .sample(next: "2026-11-15"))
        #expect(try await core.charges().of(id).count == 3)

        try await core.undo()

        #expect(try await core.charges().of(id).map(\.day.description) == ["2026-12-31"])
        #expect(try await current(id).details.renewal.next == .on("2027-01-31"))
    }

    @Test func renewalsThatPassedSinceAnEditHaveTheOldPriceOnceItIsUndone() async throws {
        let id = try await core.add(.sample(price: Money(850, "EUR"), next: "2027-01-31")).id
        try await core.edit(id, .sample(price: Money(58, "EUR"), next: "2027-01-31"))
        clock.set("2027-02-05")
        #expect(try await core.charges().of(id).map(\.amount) == [Money(58, "EUR")])

        try await core.undo()

        #expect(try await core.charges().of(id).map(\.amount) == [Money(850, "EUR")])
        #expect(try await current(id).details.renewal.next == .on("2027-02-28"))
    }

    /// Nothing about the renewals was undone, so what happened to them since stays.
    @Test func undoingANewNameLeavesTheRenewalsAlone() async throws {
        let id = try await core.add(.sample("Rent", next: "2027-01-31")).id
        try await core.edit(id, .sample("Flat", next: "2027-01-31"))
        clock.set("2027-02-05")
        let charges = try await core.charges().of(id)
        #expect(charges.count == 1)

        try await core.undo()

        #expect(try await current(id).details.name == "Rent")
        #expect(try await current(id).details.renewal.next == .on("2027-02-28"))
        #expect(try await core.charges().of(id) == charges)
    }

    @Test func savingWithoutChangingAnythingIsNotAStep() async throws {
        let added = try await core.add(.sample())
        try await core.edit(added.id, added.details)
        #expect(await core.undoable == UndoableChange(.added, [added.id]))
    }

    // MARK: States

    @Test func undoingAReturnToActiveBringsBackTheDateItEndedOn() async throws {
        let id = try await core.add(.sample(next: "2027-01-31")).id
        try await core.changeState(of: id, to: .cancelled)
        clock.set("2027-06-15")
        let ended = try await current(id)
        #expect(ended.state == .ended)
        try await core.changeState(of: id, to: .active)
        clock.set("2027-07-05")
        #expect(try await core.charges().of(id).count == 1)

        #expect(try await core.undo() == UndoableChange(.changedState, [id]))

        #expect(try await current(id) == ended)
        #expect(try await core.charges().of(id).isEmpty)
    }

    /// Had it never been marked as Ended, it would have renewed.
    @Test func undoingAnEndAccountsForTheRenewalsSince() async throws {
        let id = try await core.add(.sample(next: "2027-01-31")).id
        try await core.changeState(of: id, to: .ended)
        clock.set("2027-03-05")
        #expect(try await core.charges().of(id).isEmpty)

        try await core.undo()

        #expect(try await current(id).state == .active)
        #expect(try await core.charges().of(id).map(\.day.description) == ["2027-02-28", "2027-01-31"])
    }

    @Test func aChangeOfStateForSeveralIsOneStep() async throws {
        let rent = try await core.add(.sample("Rent"))
        let trial = try await core.add(.sample("Streamly"), state: .trial)
        let other = try await core.add(.sample("Slate Boards"))

        try await core.changeState(of: [rent.id, trial.id], to: .cancelled)
        #expect(try await core.subscriptions().matching().map(\.state) == [.active, .cancelled, .cancelled])

        #expect(try await core.undo() == UndoableChange(.changedState, [rent.id, trial.id]))
        #expect(Set(try await core.subscriptions().matching()) == [rent, trial, other])
    }

    /// Those that already have the state, can't change to it or are gone don't get in the way of the others.
    @Test func onlyThoseThatCanChangeAreChanged() async throws {
        let ended = try await core.add(.sample("Ended"), state: .ended)
        let cancelled = try await core.add(.sample("Cancelled"), state: .cancelled)
        let active = try await core.add(.sample("Active"))

        try await core.changeState(of: [ended.id, UUID(), cancelled.id, active.id], to: .cancelled)

        #expect(try await current(ended.id) == ended)
        #expect(try await current(active.id).state == .cancelled)
        #expect(await core.undoable == UndoableChange(.changedState, [active.id]))
    }

    @Test func severalOfferEveryStateThatOneOfThemCanChangeTo() {
        #expect(SubscriptionState.changes(for: [.ended]) == [.trial, .active])
        #expect(SubscriptionState.changes(for: [.ended, .active]) == [.trial, .active, .cancelled, .ended])
        #expect(SubscriptionState.changes(for: []).isEmpty)
    }

    // MARK: Charges and order

    @Test func undoingAConfirmationMakesTheChargeExpectedAgain() async throws {
        let id = try await core.add(.sample(next: "2026-12-31")).id
        let charge = try #require(try await core.charges().of(id).first)
        try await core.confirmCharge(charge.id)
        try await core.confirmCharge(charge.id)

        #expect(try await core.undo() == UndoableChange(.confirmedCharge, [id]))

        #expect(try await core.charges().of(id) == [charge])
        #expect(await core.undoable?.kind == .added)
    }

    @Test func stepsAreUndoneLatestFirstUntilNoneAreLeft() async throws {
        let id = try await core.add(.sample("One")).id
        try await core.edit(id, .sample("Two"))
        try await core.edit(id, .sample("Three"))

        try await core.undo()
        #expect(try await current(id).details.name == "Two")
        try await core.undo()
        #expect(try await current(id).details.name == "One")
        try await core.undo()
        #expect(try await core.subscriptions().matching().isEmpty)
        #expect(await core.undoable == nil)
        #expect(try await core.undo() == nil)
    }

    /// Such as one that was deleted on another device.
    @Test func aStepForSomethingThatIsGoneDoesNotBlockTheEarlierOnes() async throws {
        let storage = InMemoryStorage()
        let core = clock.core(storage)
        let kept = try await core.add(.sample("Rent"))
        try await core.edit(kept.id, .sample("Flat"))
        let gone = try await core.add(.sample("Gone"))
        _ = await storage.deleteSubscription(gone.id)

        await #expect(throws: SubscriptionError.notFound) { try await core.undo() }
        try await core.undo()

        #expect(try await core.subscriptions().matching() == [kept])
    }

    /// Each step in between saves the Charges that were expected until then.
    @Test func undoingSeveralStepsAcrossRenewalsLeavesNoTrace() async throws {
        let id = try await core.add(.sample(price: Money(850, "EUR"), next: "2027-01-31")).id
        try await core.edit(id, .sample(price: Money(85, "EUR"), next: "2027-01-31"))
        clock.set("2027-02-05")
        try await core.changeState(of: id, to: .ended)
        clock.set("2027-03-05")

        try await core.undo()
        try await core.undo()
        #expect(try await core.charges().of(id).map(\.amount) == [Money(850, "EUR"), Money(850, "EUR")])
        #expect(try await current(id).details.renewal.next == .on("2027-03-31"))

        try await core.undo()
        #expect(try await core.charges().of(id).isEmpty)
    }

    // MARK: Reminders

    @Test func aChangedReminderCanBeUndone() async throws {
        let id = try await core.add(.sample()).id
        try await core.setReminder(of: id, to: .daysBefore(3))
        try await core.setReminder(of: id, to: .off)

        #expect(try await core.undo() == UndoableChange(.changedReminder, [id]))
        #expect(try await current(id).reminderTiming == .daysBefore(3))
        #expect(try await core.undo() == UndoableChange(.changedReminder, [id]))
        #expect(try await current(id).reminderTiming == .standard)
    }

    @Test func undoingAChangedReminderLeavesTheRenewalsAlone() async throws {
        let id = try await core.add(.sample(next: "2027-01-31")).id
        try await core.setReminder(of: id, to: .daysBefore(3))
        clock.set("2027-02-05")

        try await core.undo()

        #expect(try await current(id).details.renewal.next == .on("2027-02-28"))
        #expect(try await core.charges().of(id).count == 1)
    }

    /// Such as one that was made on another device in between.
    @Test func undoingAnEditKeepsTheReminder() async throws {
        let storage = InMemoryStorage()
        let core = clock.core(storage)
        let id = try await core.add(.sample("Rent")).id
        try await core.edit(id, .sample("Flat"))
        try await clock.core(storage).setReminder(of: id, to: .daysBefore(3))

        try await core.undo()

        let subscription = try #require(try await core.subscriptions()[id])
        #expect(subscription.details.name == "Rent")
        #expect(subscription.reminderTiming == .daysBefore(3))
    }

    // MARK: Usage-based Services

    @Test func aUsageBasedServiceAndItsChargesCanBeUndone() async throws {
        let service = try await core.add(UsageBasedServiceDetails(name: "Cloudy", category: .work))
        try await core.edit(service.id, UsageBasedServiceDetails(name: "Cloudier", category: .home))
        try await core.addCharge(ChargeDetails(amount: Money(5, "USD"), day: .on("2027-01-09")), to: service.id)

        #expect(try await core.undo() == UndoableChange(.addedCharge, [service.id]))
        #expect(try await core.charges().of(service.id).isEmpty)
        #expect(try await core.undo() == UndoableChange(.edited, [service.id]))
        #expect(try await core.usageBasedServices().matching() == [service])
        #expect(try await core.undo() == UndoableChange(.added, [service.id]))
        #expect(try await core.usageBasedServices().matching().isEmpty)
    }
}
