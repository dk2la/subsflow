import Foundation
import SubsflowCore
import Testing

/// What the owner may enter when confirming what waits for review. Today is 26 December 2026.
@Suite struct EntryRulesTests {
    private let mail = FakeMail()

    private func details(price: Money?) async throws -> FindingDetails {
        try await mail.receive(ReceiptItem(service: "Nimbus", kind: .usageBased, price: price))
        return mail.core.details(of: try #require(try await mail.core.findings().first))
    }

    @Test func aCurrencyIsReadAsTyped() async throws {
        let details = try await details(price: Money(3, "USD"))
        #expect(details.currency(typed: " thb ") == "THB")
        #expect(details.currency(typed: "USD") == "USD")
        #expect(details.currency(typed: "Baht") == nil)
        #expect(details.currency(typed: "") == nil)
    }

    /// Even one that couldn't be typed.
    @Test func theCurrencyOfTheReceiptIsAccepted() async throws {
        let details = try await details(price: Money(3, "credits"))
        #expect(details.currency(typed: "credits") == "credits")
        #expect(details.currency(typed: "Credits") == nil)
    }

    @Test(arguments: [(nil, true), (Money(0, "USD"), true), (Money(3, "USD"), false)])
    func anAmountCanBeLeftOutIfTheReceiptShowsNone(price: Money?, isOptional: Bool) async throws {
        #expect(try await details(price: price).canLeaveOutAmount == isOptional)
    }

    @Test func aReceiptThatWasNotReadNeedsAnAmount() async throws {
        let details = mail.core.details(of: try await mail.receiveUnreadable("2026-12-05"))
        #expect(!details.wasRead && !details.canLeaveOutAmount)
    }

    @Test(arguments: [("850", "850"), ("34.5", "34.50"), ("9.99", "9.99"), ("0.125", "0.125"), ("1234.5", "1234.50")])
    func anAmountIsWrittenAsItCanBeTyped(amount: String, text: String) throws {
        let price = Money(try #require(Decimal(string: amount)), "EUR")
        #expect(price.typedAmount == text)
    }

    @Test func aNextRenewalIsNotMoreThanAYearAgo() {
        let today = CalendarDay.on("2026-12-26")
        #expect(CalendarDay.on("2025-12-26").canBeNextRenewal(today: today))
        #expect(!CalendarDay.on("2025-12-25").canBeNextRenewal(today: today))
        #expect(CalendarDay.on("2027-12-26").canBeNextRenewal(today: today))
        #expect(CalendarDay.on("2020-01-01").canBeNextRenewal(today: today, replacing: .on("2020-01-01")))
    }
}
