import Foundation
import SubsflowCore
import Testing

/// What a widget shows, and from when, without asking the app again.
@Suite struct RenewalForecastTests {
    private let core = FakeClock("2027-01-10").core()

    /// The forecast as the widget gets it: saved by the app and read back later.
    private func forecast() async throws -> RenewalForecast {
        let saved = try JSONEncoder().encode(RenewalForecast(try await core.subscriptions().matching()))
        return try JSONDecoder().decode(RenewalForecast.self, from: saved)
    }

    private func days(
        from now: String, in zone: String = "GMT", limit: Int = 8, count: Int = 1
    ) async throws -> [UpcomingRenewals] {
        try await forecast().days(
            from: try Date(now, strategy: .iso8601), in: TimeZone(identifier: zone)!, count: count, limit: limit)
    }

    private func names(on day: String, limit: Int = 8) async throws -> [String] {
        try await days(from: "\(day)T12:00:00Z", limit: limit).flatMap { $0.renewals.map(\.name) }
    }

    @Test func aRenewalHasWhatTheWidgetShowsAndLinksTo() async throws {
        let id = try await core.add(
            .sample("Music", price: Money(Decimal(string: "12.99")!, "EUR"), next: "2027-01-20", category: .entertainment)
        ).id

        let renewal = try #require(try await days(from: "2027-01-10T12:00:00Z").first?.renewals.first)

        #expect(renewal.id == id)
        #expect(renewal.name == "Music")
        #expect(renewal.price == Money(Decimal(string: "12.99")!, "EUR"))
        #expect(renewal.day == .on("2027-01-20"))
        #expect(renewal.category == .entertainment)
        #expect(renewal.state == .active)
    }

    @Test func theSoonestComeFirstUpToTheLimit() async throws {
        try await core.add(.sample("Third", next: "2027-03-01"))
        try await core.add(.sample("First", next: "2027-01-12"))
        try await core.add(.sample("Second", next: "2027-02-01"), state: .trial)

        #expect(try await names(on: "2027-01-10") == ["First", "Second", "Third"])
        #expect(try await names(on: "2027-01-10", limit: 2) == ["First", "Second"])
    }

    @Test func onlySubscriptionsThatRenewAreListed() async throws {
        try await core.add(.sample("Trial"), state: .trial)
        try await core.add(.sample("Cancelled"), state: .cancelled)
        try await core.add(.sample("Ended"), state: .ended)
        #expect(try await names(on: "2027-01-10") == ["Trial"])
    }

    /// The app may stay closed for months.
    @Test func aPassedRenewalMovesToItsNextDate() async throws {
        try await core.add(.sample("Monthly", next: "2027-01-31"))
        try await core.add(.sample("Later", every: .init(1, .year), next: "2027-02-10"))

        #expect(try await names(on: "2027-01-31") == ["Monthly", "Later"])
        #expect(try await names(on: "2027-02-01") == ["Later", "Monthly"])
        // 31 January, 28 February, 31 March: the day of the month isn't lost on the way.
        #expect(try await days(from: "2027-03-01T12:00:00Z").first?.renewals.first?.day == .on("2027-03-31"))
    }

    @Test func aTrialIsActiveOnceItEnded() async throws {
        try await core.add(.sample(next: "2027-01-20"), state: .trial)
        #expect(try await days(from: "2027-01-20T12:00:00Z").first?.renewals.first?.state == .trial)
        let after = try #require(try await days(from: "2027-01-21T12:00:00Z").first?.renewals.first)
        #expect(after.state == .active)
        #expect(after.day == .on("2027-02-20"))
    }

    @Test func eachDayStartsAtTheOwnersMidnight() async throws {
        try await core.add(.sample(next: "2027-01-11"))

        let days = try await days(from: "2027-01-10T20:00:00Z", in: "Asia/Bangkok", count: 3)

        // It is already 03:00 on the 11th in Bangkok.
        #expect(days.map(\.day) == [.on("2027-01-11"), .on("2027-01-12"), .on("2027-01-13")])
        #expect(try days.map(\.start) == [
            Date("2027-01-10T20:00:00Z", strategy: .iso8601), Date("2027-01-11T17:00:00Z", strategy: .iso8601),
            Date("2027-01-12T17:00:00Z", strategy: .iso8601),
        ])
        #expect(days.map { $0.renewals.first?.day } == [.on("2027-01-11"), .on("2027-02-11"), .on("2027-02-11")])
    }

    /// In São Paulo, 4 November 2018 began at 01:00.
    @Test func aDayWithoutAMidnightStartsWhenItBegins() async throws {
        let days = try await days(from: "2018-11-03T12:00:00Z", in: "America/Sao_Paulo", count: 2)
        #expect(days.map(\.day) == [.on("2018-11-03"), .on("2018-11-04")])
        #expect(days.last?.start == (try Date("2018-11-04T03:00:00Z", strategy: .iso8601)))
    }

    @Test func thereIsADayEvenWithNothingToRenew() async throws {
        let days = try await days(from: "2027-01-10T12:00:00Z", count: 2)
        #expect(days.map(\.renewals) == [[], []])
    }

    @Test func aForecastChangesOnlyWithWhatItShows() async throws {
        let id = try await core.add(.sample(next: "2027-01-31")).id
        let before = try await forecast()
        try await core.setReminder(of: id, to: .daysBefore(3))
        #expect(try await forecast() == before)
        try await core.edit(id, .sample(next: "2027-02-01"))
        #expect(try await forecast() != before)
    }
}
