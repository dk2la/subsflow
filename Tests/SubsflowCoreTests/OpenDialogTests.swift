import Foundation
import SubsflowCore
import Testing

/// Saving a dialog that was open while something else changed. Only what the owner changed in it counts.
@Suite struct OpenDialogTests {
    private let mail = FakeMail()
    private var core: Subsflow { mail.core }

    private func track() async throws -> Subscription {
        try await mail.receive(.receipt("2026-12-05"))
        let finding = try #require(try await core.findings().first)
        return try await core.confirm(finding.id, as: .streamly())
    }

    @Test func aPriceChangeFoundMeanwhileStays() async throws {
        let id = try await track().id
        mail.clock.set("2027-01-06")
        let shown = try #require(try await core.subscriptions()[id]).details
        try await mail.receive(.receipt("2027-01-05", 12))

        var edited = shown
        edited.name = "Streamly Family"
        try await core.edit(id, edited, from: shown)

        let details = try #require(try await core.subscriptions()[id]).details
        #expect(details.name == "Streamly Family")
        #expect(details.price == Money(12, "EUR"))
        #expect(details.renewal.next == .on("2027-02-05"))
        #expect(try await core.notices().count == 1)
    }

    @Test func theIntervalAndTheNextRenewalAreSeparate() async throws {
        let id = try await track().id
        let shown = try #require(try await core.subscriptions()[id]).details
        var other = shown
        other.renewal.next = .on("2027-01-20")
        try await core.edit(id, other)

        var edited = shown
        edited.renewal.interval = RenewalInterval(1, .year)
        try await core.edit(id, edited, from: shown)

        let renewal = try #require(try await core.subscriptions()[id]).details.renewal
        #expect(renewal == RenewalSchedule(every: RenewalInterval(1, .year), next: .on("2027-01-20")))
    }

    @Test func savingWithoutAChangeDecidesNothing() async throws {
        let id = try await track().id
        let core = core
        let shown = try #require(try await core.subscriptions()[id]).details
        var other = shown
        other.price = Money(15, "EUR")
        try await core.edit(id, other)
        try await core.edit(id, shown, from: shown)
        #expect(try await core.subscriptions()[id]?.details.price == Money(15, "EUR"))
        try await core.undo()
        #expect(try await core.subscriptions()[id]?.details == shown)
    }

    @Test func aUsageBasedServiceKeepsWhatWasChangedMeanwhile() async throws {
        let shown = UsageBasedServiceDetails(name: "Nimbus", category: .work)
        let id = try await core.add(shown).id
        try await core.edit(id, UsageBasedServiceDetails(name: "Nimbus", category: .home))
        try await core.edit(id, UsageBasedServiceDetails(name: "Nimbus API", category: .work), from: shown)
        #expect(
            try await core.usageBasedServices()[id]?.details
                == UsageBasedServiceDetails(name: "Nimbus API", category: .home))
    }

    /// The price in the dialog is for the Receipt it showed, not for one that a Scan found meanwhile.
    /// It changes the price, unless the owner has just typed another one.
    @Test(arguments: [("9.99", "12"), ("9.49", "9.49")])
    func aReceiptFoundWhileConfirmingCountsAsANewOne(typed: String, price: String) async throws {
        let (typed, price) = (try #require(Decimal(string: typed)), try #require(Decimal(string: price)))
        try await mail.receive(.receipt("2026-11-05"))
        let shown = try #require(try await core.findings().first)
        try await mail.receive(.receipt("2026-12-05", 12))

        let id = try await core.confirm(shown.id, as: .streamly(typed, next: "2026-12-05"), seen: shown).id

        #expect(try await mail.history(id) == ["2026-12-05 12 EUR confirmed", "2026-11-05 \(typed) EUR confirmed"])
        #expect(try await core.subscriptions()[id]?.details.price == Money(price, "EUR"))
    }
}
