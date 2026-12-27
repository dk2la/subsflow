import Foundation
import SubsflowCore
import Testing

/// What a Finding suggests, and what confirming it tracks. Today is 26 December 2026.
@Suite struct ConfirmingTests {
    private let storage = InMemoryStorage()

    /// A core that has Scanned one Mailbox, in which each email shows one item.
    private func scanned(
        _ items: [(ReceiptItem, daysAgo: Double)], address: String = "owner@example.com"
    ) async throws -> Subsflow {
        let answers = items.enumerated().map { ("Receipt \($0.offset)", ReadingResult.items([$0.element.0])) }
        let core = Subsflow(
            reader: FakeReader(bySubject: Dictionary(uniqueKeysWithValues: answers)), storage: storage, now: { now },
            timeZone: { .gmt })
        let messages = items.enumerated().map {
            message(UInt64($0.offset + 1), "Receipt \($0.offset)", daysAgo: $0.element.daysAgo)
        }
        try await core.scan(FakeMailbox(messages, address: address), .last(days: 2000))
        return core
    }

    private func item(
        price: Money? = Money(9.99, "EUR"), on day: String? = nil, every interval: RenewalInterval? = .init(1, .month),
        isTrial: Bool = false, kind: ReceiptItem.Kind = .subscription
    ) -> ReceiptItem {
        ReceiptItem(
            service: "Streamly", kind: kind, price: price, date: day.map { CalendarDay.on($0).date },
            renewal: interval, isTrial: isTrial)
    }

    /// Such as `2026-12-05 9.99 EUR confirmed`, newest first.
    private func history(_ core: Subsflow, _ id: UUID) async throws -> [String] {
        try await core.charges().of(id).map { "\($0.day) \($0.amount.amount) \($0.amount.currency) \($0.status)" }
    }

    private func details(_ finding: FindingDetails) throws -> SubscriptionDetails {
        SubscriptionDetails(
            name: finding.name, price: try #require(finding.price), renewal: try #require(finding.renewal),
            category: .entertainment)
    }

    // MARK: Suggested details

    @Test func aFindingSuggestsWhatItsReceiptSays() async throws {
        let core = try await scanned([(item(price: Money(349, "THB"), on: "2026-12-05"), 21)])
        let suggested = core.details(of: try #require(try await core.findings().first))

        #expect(suggested.name == "Streamly")
        #expect(suggested.price == Money(349, "THB"))
        #expect(suggested.interval == RenewalInterval(1, .month))
        #expect(suggested.state == .active)
        #expect(suggested.renewal?.next == .on("2027-01-05"))
    }

    @Test(arguments: [
        ("2026-11-26", RenewalInterval(1, .month), "2026-12-26"),
        ("2026-12-26", RenewalInterval(1, .month), "2027-01-26"),
        ("2024-01-31", RenewalInterval(1, .month), "2026-12-31"),
        ("2023-02-10", RenewalInterval(1, .year), "2027-02-10"),
        ("2026-12-01", RenewalInterval(2, .week), "2026-12-29"),
    ])
    func theNextRenewalIsNeverInThePast(receipt: String, interval: RenewalInterval, next: String) async throws {
        let core = try await scanned([(item(on: receipt, every: interval), 1)], address: receipt + "@example.com")
        // The reader's date counts, not the email's.
        let suggested = core.details(of: try #require(try await core.findings().first))
        #expect(suggested.renewal?.next == .on(next))
    }

    @Test func missingDetailsAreNotMadeUp() async throws {
        let core = try await scanned([(item(price: nil, every: nil), 5)])
        let suggested = core.details(of: try #require(try await core.findings().first))

        #expect(suggested.price == nil)
        #expect(suggested.interval == nil)
        #expect(suggested.renewal == nil)
        #expect(suggested.renewal(every: RenewalInterval(1, .month))?.next == .on("2027-01-21"))
        #expect(suggested.renewal(every: RenewalInterval(0, .month)) == nil)
    }

    @Test func anOlderReceiptFillsInWhatTheNewestLeavesOut() async throws {
        let core = try await scanned([
            (item(price: Money(8.99, "EUR"), on: "2026-11-05"), 51), (item(on: "2026-12-05", every: nil), 21),
        ])
        let suggested = core.details(of: try #require(try await core.findings().first))
        #expect(suggested.price == Money(9.99, "EUR"))
        #expect(suggested.renewal?.next == .on("2027-01-05"))
    }

    @Test func whenATrialEndsIsOnlyKnownIfTheReceiptSaysSo() async throws {
        let unknown = try await scanned([(item(isTrial: true), 3)], address: "a@example.com")
        let known = try await scanned([(item(on: "2027-01-06", isTrial: true), 3)], address: "b@example.com")
        let findings = try await known.findings()
        #expect(findings.map { unknown.details(of: $0).state } == [.trial, .trial])
        #expect(findings.map { unknown.details(of: $0).renewal?.next } == [nil, .on("2027-01-06")])
        #expect(known.details(of: findings[0]).renewal(every: RenewalInterval(1, .month)) == nil)
    }

    // MARK: Confirming a Subscription

    @Test func aFindingIsNotTrackedUntilConfirmed() async throws {
        let core = try await scanned([(item(on: "2026-12-05"), 21)])
        #expect(try await core.subscriptions().count(in: nil) == 0)
        #expect(try await core.charges() == ChargeHistory())
        let finding = try #require(try await core.findings().first)

        let added = try await core.confirm(finding.id, as: details(core.details(of: finding)))

        let tracked = try #require(try await core.subscriptions()[added.id])
        #expect(tracked == added)
        #expect(tracked.state == .active)
        #expect(tracked.details.price == Money(9.99, "EUR"))
        #expect(tracked.source?.mailbox == "owner@example.com")
        #expect(try await history(core, added.id) == ["2026-12-05 9.99 EUR confirmed"])
        #expect(try await core.findings().isEmpty)
    }

    @Test func aConfirmedFindingDoesNotReturnWithTheNextScan() async throws {
        let core = try await scanned([(item(on: "2026-12-05"), 21)])
        let finding = try #require(try await core.findings().first)
        let id = try await core.confirm(finding.id, as: details(core.details(of: finding))).id

        _ = try await scanned([(item(on: "2026-12-05"), 21)])

        #expect(try await core.findings().isEmpty)
        #expect(try await core.subscriptions().count(in: nil) == 1)
        #expect(try await history(core, id).count == 1)
        await #expect(throws: FindingError.notFound) {
            try await core.confirm(finding.id, as: details(core.details(of: finding)))
        }
    }

    /// Two devices can confirm it before they sync.
    @Test func aFindingBecomesTheSameItemOnEveryDevice() async throws {
        let receipts = [(item(on: "2026-12-05"), 21.0)]
        let first = try await scanned(receipts)
        let finding = try #require(try await first.findings().first)
        let second = ConfirmingTests()
        let otherCore = try await second.scanned(receipts)

        let a = try await first.confirm(finding.id, as: details(first.details(of: finding)))
        let b = try await otherCore.confirm(finding.id, as: details(first.details(of: finding)))

        #expect(a.id == b.id)
        #expect(try await first.charges().of(a.id) == otherCore.charges().of(b.id))
    }

    @Test func everyReceiptBecomesAConfirmedChargeOfItsOwnAmount() async throws {
        let core = try await scanned([
            (item(price: Money(8.99, "EUR"), on: "2026-11-05"), 51), (item(on: "2026-12-05"), 21),
            (item(price: nil, on: "2026-10-05"), 82), (item(price: Money(0, "EUR"), on: "2026-09-05"), 112),
            (item(price: Money(8.99, "EUR"), on: "2026-08-05", isTrial: true), 143),
        ])
        let finding = try #require(try await core.findings().first)
        let id = try await core.confirm(finding.id, as: details(core.details(of: finding))).id
        #expect(try await history(core, id) == ["2026-12-05 9.99 EUR confirmed", "2026-11-05 8.99 EUR confirmed"])
    }

    /// The owner may set the renewal to the day the Receipt is for.
    @Test func aRenewalWithAReceiptGetsNoExpectedCharge() async throws {
        let core = try await scanned([(item(on: "2026-12-26"), 0)])
        let finding = try #require(try await core.findings().first)
        var chosen = try details(core.details(of: finding))
        chosen.renewal.next = .on("2026-12-26")
        let id = try await core.confirm(finding.id, as: chosen).id

        let later = Subsflow(
            reader: FakeReader(), storage: storage, now: { daysAgo(-3) }, timeZone: { .gmt })
        #expect(try await history(later, id) == ["2026-12-26 9.99 EUR confirmed"])
    }

    @Test func aRenewalThatIsOnlyAnnouncedIsNotYetACharge() async throws {
        let core = try await scanned([(item(on: "2027-01-03"), 1)])
        let finding = try #require(try await core.findings().first)
        #expect(core.details(of: finding).renewal?.next == .on("2027-01-03"))
        let id = try await core.confirm(finding.id, as: details(core.details(of: finding))).id
        #expect(try await history(core, id) == [])
    }

    @Test func aTrialIsTrackedAsOne() async throws {
        let core = try await scanned([(item(on: "2027-01-06", isTrial: true), 3)])
        let finding = try #require(try await core.findings().first)
        let added = try await core.confirm(finding.id, as: details(core.details(of: finding)), state: .trial)
        #expect(try await core.subscriptions()[added.id]?.state == .trial)
        #expect(try await history(core, added.id) == [])
    }

    @Test func detailsThatCannotBeRightAreRefused() async throws {
        let core = try await scanned([(item(on: "2026-12-05"), 21)])
        let finding = try #require(try await core.findings().first)
        var wrong = try details(core.details(of: finding))
        wrong.price.amount = 0
        await #expect(throws: SubscriptionError.invalid([.price])) { try await core.confirm(finding.id, as: wrong) }
        #expect(try await core.findings() == [finding])
        #expect(try await core.subscriptions().count(in: nil) == 0)
    }

    @Test func theSameServiceInAnotherMailboxStaysAFinding() async throws {
        _ = try await scanned([(item(on: "2026-12-05"), 21)], address: "home@example.com")
        let core = try await scanned([(item(on: "2026-12-05"), 21)], address: "work@example.com")
        let finding = try #require(try await core.findings().first)

        try await core.confirm(finding.id, as: details(core.details(of: finding)))
        #expect(try await core.findings().map(\.mailbox) == ["work@example.com"])
        let other = try #require(try await core.findings().first)
        try await core.confirm(other.id, as: details(core.details(of: other)))

        #expect(
            Set(try await core.subscriptions().matching().compactMap(\.source?.mailbox))
                == ["home@example.com", "work@example.com"])
    }

    @Test func editingKeepsTheMailbox() async throws {
        let core = try await scanned([(item(on: "2026-12-05"), 21)])
        let finding = try #require(try await core.findings().first)
        let added = try await core.confirm(finding.id, as: details(core.details(of: finding)))
        try await core.edit(added.id, .sample("Renamed", next: "2027-01-05"))
        #expect(try await core.subscriptions()[added.id]?.source == added.source)
        #expect(try await core.findings().isEmpty)
    }

    // MARK: Confirming a Usage-based Service

    @Test func aUsageBasedServiceKeepsEveryChargeAndItsMailbox() async throws {
        let usage = item(price: Money(3.2, "USD"), on: "2026-12-05", every: nil, kind: .usageBased)
        let core = try await scanned([
            (usage, 21), (usage, 20), (item(price: Money(7, "USD"), on: "2026-11-05", kind: .usageBased), 51),
        ])
        let finding = try #require(try await core.findings().first)
        let details = UsageBasedServiceDetails(name: "Streamly", category: .work)

        await #expect(throws: FindingError.notFound) { try await core.confirm(finding.id, as: .sample()) }
        let added = try await core.confirm(finding.id, as: details)

        #expect(try await core.usageBasedServices().matching() == [added])
        #expect(added.details == details)
        #expect(added.source?.mailbox == "owner@example.com")
        #expect(
            try await history(core, added.id) == [
                "2026-12-05 3.2 USD confirmed", "2026-12-05 3.2 USD confirmed", "2026-11-05 7 USD confirmed",
            ])
        #expect(try await core.findings().isEmpty)
    }

    // MARK: Privacy

    @Test func emailTextIsNotStored() async throws {
        let core = Subsflow(reader: FakeReader(.items([.streamly()])), storage: storage, now: { now })
        try await core.scan(FakeMailbox([message(1, text: "SECRET TEXT €9.99")]), .last(days: 30))
        let stored = try await JSONEncoder().encode(storage.scannedEmails())
        #expect(!String(decoding: stored, as: UTF8.self).contains("SECRET TEXT"))
    }

    // MARK: Undo

    @Test func undoingAConfirmationBringsTheFindingBack() async throws {
        let core = try await scanned([(item(on: "2026-12-05"), 21), (item(on: "2026-11-05"), 51)])
        let finding = try #require(try await core.findings().first)
        let confirmed = try await core.confirm(finding.id, as: details(core.details(of: finding)))
        let charges = try await history(core, confirmed.id)
        #expect(charges.count == 2)

        #expect(try await core.undo() == UndoableChange(.confirmedFinding, [confirmed.id]))
        #expect(try await core.subscriptions().matching().isEmpty)
        #expect(try await core.charges().of(confirmed.id).isEmpty)
        #expect(try await core.findings() == [finding])

        let again = try await core.confirm(finding.id, as: details(core.details(of: finding)))
        #expect(again == confirmed)
        #expect(try await history(core, again.id) == charges)
    }

    @Test func confirmingAUsageBasedServiceCanBeUndoneToo() async throws {
        let core = try await scanned([(item(on: "2026-12-05", kind: .usageBased), 21)])
        let finding = try #require(try await core.findings().first)
        let service = try await core.confirm(
            finding.id, as: UsageBasedServiceDetails(name: "Streamly", category: .work))
        #expect(try await core.charges().of(service.id).count == 1)

        #expect(try await core.undo() == UndoableChange(.confirmedFinding, [service.id]))
        #expect(try await core.usageBasedServices().matching().isEmpty)
        #expect(try await core.charges().of(service.id).isEmpty)
        #expect(try await core.findings() == [finding])
    }
}
