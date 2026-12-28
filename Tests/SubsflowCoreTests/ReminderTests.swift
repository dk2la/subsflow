import Foundation
import SubsflowCore
import Testing

/// Which reminders are due, and when. The clock shows noon, and reminders arrive at 09:00.
@Suite struct ReminderTests {
    private let clock = FakeClock("2027-01-10")
    private let core: Subsflow

    init() { core = clock.core() }

    private func days(_ limit: Int = 64) async throws -> [String] {
        try await core.reminders(limit: limit).map(\.day.description)
    }

    @Test func aTrialRemindsTwoDaysBeforeItEnds() async throws {
        let trial = try await core.add(.sample(price: Money(12, "EUR"), next: "2027-01-20"), state: .trial)

        let reminders = try await core.reminders()

        #expect(reminders.map(\.day) == [.on("2027-01-18")])
        #expect(reminders.first?.event == .trialEnd)
        #expect(reminders.first?.eventDay == .on("2027-01-20"))
        #expect(reminders.first?.subscription == trial)
    }

    @Test(arguments: [RenewalInterval(1, .year), .init(12, .month), .init(52, .week), .init(365, .day), .init(2, .year)])
    func aYearlyRenewalRemindsSevenDaysBefore(every interval: RenewalInterval) async throws {
        try await core.add(.sample(every: interval, next: "2027-03-05"))
        let reminder = try #require(try await core.reminders().first)
        #expect(reminder.day == .on("2027-02-26"))
        #expect(reminder.event == .renewal)
    }

    @Test(arguments: [RenewalInterval(1, .month), .init(6, .month), .init(11, .month), .init(4, .week), .init(30, .day)])
    func aMoreFrequentRenewalHasNoReminder(every interval: RenewalInterval) async throws {
        try await core.add(.sample(every: interval, next: "2027-03-05"))
        #expect(try await core.reminders().isEmpty)
    }

    @Test func aReminderIsDueUntilNineInTheMorningOfItsDay() async throws {
        let storage = InMemoryStorage()
        try await storage.save(SubsflowCore.Subscription(details: .sample(next: "2027-01-20"), state: .trial))
        func due(at time: String, in zone: String) async throws -> Int {
            let now = try Date(time, strategy: .iso8601)
            return try await Subsflow(
                reader: FakeReader(), storage: storage, now: { now }, timeZone: { TimeZone(identifier: zone)! }
            ).reminders().count
        }

        #expect(try await due(at: "2027-01-18T08:59:00Z", in: "GMT") == 1)
        #expect(try await due(at: "2027-01-18T09:00:00Z", in: "GMT") == 0)
        #expect(try await due(at: "2027-01-18T01:59:00Z", in: "Asia/Bangkok") == 1)
        #expect(try await due(at: "2027-01-18T02:00:00Z", in: "Asia/Bangkok") == 0)
    }

    @Test func theSoonestRemindersComeFirstAndWinWhenThereAreTooMany() async throws {
        for next in ["2027-09-01", "2027-03-01", "2027-06-01"] {
            try await core.add(.sample(every: .init(1, .year), next: next))
        }
        try await core.add(.sample(next: "2027-04-01"), state: .trial)

        #expect(try await days() == ["2027-02-22", "2027-03-30", "2027-05-25", "2027-08-25"])
        #expect(try await days(2) == ["2027-02-22", "2027-03-30"])
    }

    /// The app may not be opened again between two renewals.
    @Test func laterRenewalsOfTheNextTwelveMonthsRemindToo() async throws {
        try await core.add(.sample(every: .init(1, .year), next: "2027-01-12"))
        #expect(try await days() == ["2028-01-05"])

        try await core.add(.sample(every: .init(1, .year), next: "2027-01-19"), state: .trial)
        #expect(try await days() == ["2027-01-17", "2028-01-05"])
        clock.set("2027-01-17")
        #expect(try await days() == ["2028-01-05", "2028-01-12"])
    }

    @Test func aYearlySubscriptionFarAwayStillHasItsReminder() async throws {
        try await core.add(.sample(every: .init(3, .year), next: "2029-06-08"))
        #expect(try await days() == ["2029-06-01"])
    }

    @Test func anAdjustedReminderComesThatManyDaysBefore() async throws {
        let trial = try await core.add(.sample(next: "2027-01-31"), state: .trial).id
        let monthly = try await core.add(.sample(next: "2027-11-30")).id
        #expect(try await days() == ["2027-01-29"])

        try await core.setReminder(of: trial, to: .daysBefore(5))
        try await core.setReminder(of: monthly, to: .daysBefore(3))
        #expect(try await days() == ["2027-01-26", "2027-11-27", "2027-12-27"])

        try await core.setReminder(of: trial, to: .standard)
        try await core.setReminder(of: monthly, to: .standard)
        #expect(try await days() == ["2027-01-29"])
    }

    @Test func aTrialsReminderIsNotCarriedOverToItsRenewals() async throws {
        let id = try await core.add(.sample(every: .init(1, .year), next: "2027-01-31"), state: .trial).id
        try await core.setReminder(of: id, to: .daysBefore(5))
        clock.set("2027-02-01")
        #expect(try await days() == ["2028-01-24"])
    }

    @Test func remindersCanBeTurnedOffForASubscriptionAndOnAgain() async throws {
        let id = try await core.add(.sample(every: .init(1, .year), next: "2027-01-31"), state: .trial).id
        try await core.setReminder(of: id, to: .off)
        #expect(try await days().isEmpty)
        clock.set("2027-02-01")
        #expect(try await days().isEmpty)

        try await core.setReminder(of: id, to: .standard)
        #expect(try await days() == ["2028-01-24"])
    }

    @Test func aChangedDateMovesTheReminderAndKeepsItsTiming() async throws {
        let id = try await core.add(.sample(next: "2027-01-31"), state: .trial).id
        try await core.setReminder(of: id, to: .daysBefore(4))
        try await core.edit(id, .sample(next: "2027-02-20"))
        #expect(try await days() == ["2027-02-16"])
    }

    @Test func cancelledAndEndedSubscriptionsHaveNoReminders() async throws {
        let id = try await core.add(.sample(next: "2027-01-31"), state: .trial).id
        for state in [SubscriptionState.cancelled, .ended] {
            try await core.changeState(of: id, to: state)
            #expect(try await days().isEmpty)
        }
        try await core.changeState(of: id, to: .trial)
        #expect(try await days() == ["2027-01-29"])
    }

    @Test func aReminderKeepsItsIdUntilItsRenewalMoves() async throws {
        let id = try await core.add(.sample(next: "2027-01-31"), state: .trial).id
        let first = try await core.reminders().map(\.id)
        try await core.setReminder(of: id, to: .daysBefore(4))
        #expect(try await core.reminders().map(\.id) == first)
        try await core.edit(id, .sample(next: "2027-02-01"))
        #expect(try await core.reminders().map(\.id) != first)
    }

    @Test func theReminderOfASubscriptionThatIsGoneIsAnError() async throws {
        await #expect(throws: SubscriptionError.notFound) { try await core.setReminder(of: UUID(), to: .off) }
    }
}
