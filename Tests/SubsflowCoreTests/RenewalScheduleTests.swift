import Foundation
import SubsflowCore
import Testing

@Suite struct RenewalScheduleTests {
    private func renewals(_ count: Int, _ unit: RenewalInterval.Unit, from day: String, _ times: Int) -> [String] {
        var schedule = RenewalSchedule(every: RenewalInterval(count, unit), next: .on(day))
        return (0..<times).map { _ in
            schedule.advance()
            return schedule.next.description
        }
    }

    @Test func aMonthlyRenewalOnThe31stReturnsToThe31st() {
        #expect(
            renewals(1, .month, from: "2027-01-31", 4) == ["2027-02-28", "2027-03-31", "2027-04-30", "2027-05-31"])
        #expect(renewals(1, .month, from: "2027-12-31", 2) == ["2028-01-31", "2028-02-29"])
    }

    @Test func aYearlyRenewalOnLeapDayReturnsToLeapDay() {
        #expect(
            renewals(1, .year, from: "2028-02-29", 4) == ["2029-02-28", "2030-02-28", "2031-02-28", "2032-02-29"])
    }

    @Test func anyIntervalWorks() {
        #expect(renewals(10, .day, from: "2027-03-25", 2) == ["2027-04-04", "2027-04-14"])
        #expect(renewals(6, .week, from: "2026-12-27", 1) == ["2027-02-07"])
        #expect(renewals(3, .month, from: "2026-11-30", 2) == ["2027-02-28", "2027-05-30"])
        #expect(renewals(18, .month, from: "2027-08-15", 1) == ["2029-02-15"])
        #expect(renewals(2, .year, from: "2027-01-18", 1) == ["2029-01-18"])
    }

    @Test func aNewDateReplacesTheDayOfTheMonth() {
        var schedule = RenewalSchedule(every: .init(1, .month), next: .on("2027-01-31"))
        schedule.next = .on("2027-02-15")
        schedule.advance()
        #expect(schedule.next == .on("2027-03-15"))
    }

    /// Saving an edit of the price, say, sets the same date again.
    @Test func settingTheSameDateKeepsTheDayOfTheMonth() {
        var schedule = RenewalSchedule(every: .init(1, .month), next: .on("2027-01-31"))
        schedule.advance()
        schedule.next = .on("2027-02-28")
        schedule.advance()
        #expect(schedule.next == .on("2027-03-31"))
    }
}
