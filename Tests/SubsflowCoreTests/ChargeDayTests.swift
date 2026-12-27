import SubsflowCore
import Testing

/// Correcting the day of a Charge before confirming what waits for review. Today is 26 December 2026.
@Suite struct ChargeDayTests {
    private let mail = FakeMail()
    private var core: Subsflow { mail.core }

    @Test func aSubscriptionIsChargedOnTheCorrectedDay() async throws {
        try await mail.receive(.receipt("2026-11-03"), .receipt("2026-12-05"))
        let finding = try #require(try await core.findings().first)
        let suggested = core.details(of: finding)
        #expect(suggested.chargeDay == .on("2026-12-05"))
        #expect(suggested.charged(on: .on("2026-12-03")).renewal?.next == .on("2027-01-03"))

        let id = try await core.confirm(
            finding.id, as: .streamly(next: "2027-01-03"), chargedOn: .on("2026-12-03")).id
        #expect(try await mail.history(id) == ["2026-12-03 9.99 EUR confirmed", "2026-11-03 9.99 EUR confirmed"])

        // The next Receipt counts as usual.
        mail.clock.set("2027-01-04")
        try await mail.receive(.receipt("2027-01-03"))
        #expect(try await mail.history(id).first == "2027-01-03 9.99 EUR confirmed")
        #expect(try await core.subscriptions()[id]?.details.renewal.next == .on("2027-02-03"))
        #expect(try await core.notices().isEmpty)
    }

    @Test func aUsageBasedServiceIsChargedOnTheCorrectedDay() async throws {
        try await mail.receive(ReceiptItem(service: "Nimbus", kind: .usageBased, price: Money(3, "USD")), on: "2026-12-20")
        let finding = try #require(try await core.findings().first)
        let id = try await core.confirm(
            finding.id, as: UsageBasedServiceDetails(name: "Nimbus", category: .work), amount: Money(4, "USD"),
            chargedOn: .on("2026-12-18")).id
        #expect(try await mail.history(id) == ["2026-12-18 4 USD confirmed"])
    }

    @Test func aReceiptFilledInIsChargedOnTheCorrectedDay() async throws {
        let first = try await mail.receiveUnreadable("2026-12-05")
        #expect(core.details(of: first).chargeDay == .on("2026-12-05"))
        let id = try await core.confirm(first, as: .streamly(), chargedOn: .on("2026-12-04"))
        #expect(try await mail.history(id) == ["2026-12-04 9.99 EUR confirmed"])

        let second = try await mail.receiveUnreadable("2026-11-07")
        try await core.confirm(second, as: .streamly(), chargedOn: .on("2026-11-05"))
        #expect(try await mail.history(id) == ["2026-12-04 9.99 EUR confirmed", "2026-11-05 9.99 EUR confirmed"])
    }

    @Test func aDayStillToComeIsRefused() async throws {
        try await mail.receive(.receipt("2026-12-05"))
        let id = try #require(try await core.findings().first).id
        await #expect(throws: ChargeError.invalid([.day])) {
            try await core.confirm(id, as: .streamly(), chargedOn: .on("2026-12-27"))
        }
        let unreadable = try await mail.receiveUnreadable("2026-12-20")
        await #expect(throws: ChargeError.invalid([.day])) {
            try await core.confirm(unreadable, as: .streamly(), chargedOn: .on("2026-12-27"))
        }
        #expect(try await core.subscriptions().count(in: nil) == 0)
        #expect(try await core.unreadableReceipts().count == 1)
    }

    /// Neither is for a Charge.
    @Test func aTrialAndAnAnnouncementHaveNoChargeDay() async throws {
        try await mail.receive(.receipt("2026-12-20", isTrial: true))
        try await mail.receive(
            ReceiptItem(service: "Nimbus", kind: .subscription, price: Money(3, "USD"), date: CalendarDay.on("2027-01-05").date),
            on: "2026-12-20")
        #expect(try await core.findings().map { core.details(of: $0).chargeDay } == [nil, nil])
    }

    /// Far east of UTC, noon UTC is on the next day already.
    @Test(arguments: ["GMT", "Pacific/Auckland", "Pacific/Pago_Pago"])
    func theDayIsTheSameWhereverTheOwnerIs(timeZone: String) async throws {
        try await mail.receive(.receipt("2026-12-05"))
        let core = mail.clock.core(mail.storage, timeZone: timeZone)
        let finding = try #require(try await core.findings().first)
        #expect(core.details(of: finding).chargeDay == .on("2026-12-05"))
        let id = try await core.confirm(finding.id, as: .streamly(), chargedOn: .on("2026-12-04")).id
        #expect(try await core.charges().of(id).map(\.day) == [.on("2026-12-04")])
    }
}
