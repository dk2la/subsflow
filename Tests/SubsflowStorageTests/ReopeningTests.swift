import Foundation
import SubsflowCore
import SubsflowStorage
import Testing

/// What the core still knows after the app was closed and opened again.
@Suite final class ReopeningTests {
    private let folder = URL.temporaryDirectory.appending(path: "subsflow-tests-\(UUID().uuidString)")
    private let reader = CountingReader()

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// A new core on the same store, in a folder that doesn't exist at first.
    private func open(
        on day: String = "2026-12-26", reader: (any ReceiptReader)? = nil, connector: any MailboxConnector = NoConnector(),
        secrets: InMemorySecrets = InMemorySecrets()
    ) throws -> Subsflow {
        let now = CalendarDay(day)!.date
        return Subsflow(
            reader: reader ?? self.reader,
            storage: try SwiftDataStorage(url: folder.appending(path: "Subsflow.store")), connector: connector,
            secrets: secrets, now: { now }, timeZone: { .gmt })
    }

    private let slate = SubscriptionDetails(
        name: "Slate Boards", price: Money(Decimal(string: "1234567.89")!, "USD"),
        renewal: RenewalSchedule(every: RenewalInterval(6, .week), next: CalendarDay("2027-03-01")!),
        category: .aiTools)

    @Test func anAddedSubscriptionIsStillThere() async throws {
        let added = try await open().add(slate)

        #expect(try await open().subscriptions().matching() == [added])
        #expect(added.details == slate)
    }

    @Test func anEditIsStillThere() async throws {
        let core = try open()
        let first = try await core.add(slate)
        let second = try await core.add(slate)
        var details = slate
        details.name = "Rent"
        details.price = Money(Decimal(string: "0.1")!, "EUR")
        details.renewal = RenewalSchedule(every: RenewalInterval(1, .month), next: CalendarDay("2027-01-31")!)
        details.category = .home

        try await core.edit(first.id, details)

        let list = try await open().subscriptions()
        #expect(list.count(in: nil) == 2)
        #expect(list[first.id]?.details == details)
        #expect(list[second.id] == second)
    }

    @Test func aRenewalMovedToAShorterMonthStillReturnsToThe31st() async throws {
        var details = slate
        details.renewal = RenewalSchedule(every: RenewalInterval(1, .month), next: CalendarDay("2027-01-31")!)
        details.renewal.advance()
        let added = try await open().add(details)

        var reopened = try #require(try await open().subscriptions()[added.id]).details.renewal
        #expect(reopened.next.description == "2027-02-28")
        reopened.advance()
        #expect(reopened.next.description == "2027-03-31")
    }

    @Test(arguments: SubscriptionState.allCases)
    func aStateIsStillThere(state: SubscriptionState) async throws {
        let id = try await open().add(slate, state: .active).id
        try await open().changeState(of: id, to: state)
        #expect(try await open().subscriptions()[id]?.state == state)
    }

    @Test(arguments: [
        CancellationLink.known, .removed, .own(WebLink("https://slate.example/cancel?plan=1#now")!),
    ])
    func aCancellationLinkIsStillThere(link: CancellationLink) async throws {
        var details = slate
        details.cancellationLink = link
        let id = try await open().add(details).id
        #expect(try await open().subscriptions()[id]?.details == details)
    }

    @Test func chargesAreStillThereAndCountedOnce() async throws {
        let id = try await open().add(slate).id
        let first = try #require(try await open(on: "2027-04-20").charges().of(id).last)
        try await open(on: "2027-04-20").confirmCharge(first.id)

        let charges = try await open(on: "2027-04-20").charges().of(id)

        #expect(charges.map(\.day.description) == ["2027-04-12", "2027-03-01"])
        #expect(charges.map(\.status) == [.expected, .confirmed])
        #expect(charges.allSatisfy { $0.amount == slate.price && $0.itemID == id })
        #expect(try await open(on: "2027-04-20").subscriptions()[id]?.details.renewal.next.description == "2027-05-24")
    }

    @Test func aUsageBasedServiceAndItsChargesAreStillThere() async throws {
        let cloud = UsageBasedServiceDetails(name: "Nimbus Cloud", category: .aiTools)
        let first = try await open().add(cloud)
        let second = try await open().add(cloud)
        let edited = UsageBasedServiceDetails(name: "Nimbus", category: .work)
        try await open().edit(first.id, edited)
        let charge = try await open().addCharge(
            ChargeDetails(amount: Money(Decimal(string: "0.375")!, "KWD"), day: CalendarDay("2026-12-01")!),
            to: first.id)

        let services = try await open().usageBasedServices()
        #expect(services.count(in: nil) == 2)
        #expect(services[first.id]?.details == edited)
        #expect(services[second.id] == second)
        #expect(try await open().charges().of(first.id) == [charge])
        #expect(try await open().subscriptions().count(in: nil) == 0)
    }

    @Test func confirmingAChargeThatIsGoneIsAnError() async throws {
        await #expect(throws: ChargeError.notFound) { try await open().confirmCharge("gone") }
    }

    @Test func aScannedEmailIsNotReadAgain() async throws {
        try await open().scan(OneEmail(), .last(days: 30))
        let findings = try await open().findings()
        #expect(findings.map(\.service) == ["Streamly"])

        let report = try await open().scan(OneEmail(), .last(days: 30))

        #expect(report.alreadyScanned == 1)
        #expect(await reader.reads == 1)
        #expect(try await open().findings() == findings)
    }

    @Test func aMailboxKeepsItsConnectionAndLastScanWhenItSwitches() async throws {
        func storage() throws -> SwiftDataStorage { try SwiftDataStorage(url: folder.appending(path: "Subsflow.store")) }
        let lastScan = CalendarDay("2026-12-26")!.date
        try await storage().connectMailbox("owner@example.com", through: .composio(account: "ca_1"))
        try await storage().saveLastScan(of: "owner@example.com", lastScan)
        for connection in [MailboxConnection.composio(account: "ca_1"), .appPassword, .composio(account: "ca_2")] {
            try await storage().connectMailbox("owner@example.com", through: connection)
            #expect(
                try await storage().mailboxes() == [
                    ConnectedMailbox(address: "owner@example.com", connection: connection, lastScan: lastScan)
                ])
        }
    }

    @Test func aConnectedMailboxAndItsLastScanAreStillThere() async throws {
        let secrets = InMemorySecrets()
        func core() throws -> Subsflow { try open(connector: OneEmailConnector(), secrets: secrets) }
        try await core().connect("owner@example.com", appPassword: Secret("made up"))
        try await core().connect("other@example.com", appPassword: Secret("made up"))
        #expect(try await core().mailboxes().map(\.lastScan) == [nil, nil])

        try await core().scan("owner@example.com", .last(days: 30))
        try await core().disconnect("other@example.com")

        let mailboxes = try await core().mailboxes()
        #expect(mailboxes.map(\.address) == ["owner@example.com"])
        #expect(mailboxes.first?.connection == .appPassword)
        #expect(mailboxes.first?.lastScan == CalendarDay("2026-12-26")!.date)
    }

    @Test func confirmedItemsStillKnowTheirMailbox() async throws {
        try await open().scan(OneEmail(), .last(days: 30))
        let usage = CountingReader(kind: .usageBased)
        try await open(reader: usage).scan(OneEmail(address: "work@example.com"), .last(days: 30))
        let findings = try await open().findings()
        #expect(findings.map(\.kind) == [.subscription, .usageBased])

        let subscription = try await open().confirm(findings[0].id, as: slate)
        let service = try await open().confirm(
            findings[1].id, as: UsageBasedServiceDetails(name: "Nimbus", category: .work))

        #expect(try await open().subscriptions().matching() == [subscription])
        #expect(try await open().usageBasedServices().matching() == [service])
        #expect(subscription.source?.mailbox == "owner@example.com")
        #expect(service.source?.mailbox == "work@example.com")
        #expect(try await open().charges().of(service.id).count == 1)
        #expect(try await open().findings().isEmpty)
    }

    @Test func aMergedItemKeepsAllItsSourcesAndWhatWasDecided() async throws {
        let sources = ["home", "work", "old"].map { ItemSource(mailbox: "\($0)@example.com", findingID: "made up|\($0)") }
        let day = CalendarDay("2026-12-01")!
        var subscription = SubsflowCore.Subscription(
            details: slate, decisions: OwnerDecisions(price: day, renewal: CalendarDay("2026-12-02"), state: nil))
        subscription.sources = sources
        var service = UsageBasedService(details: UsageBasedServiceDetails(name: "Nimbus", category: .work))
        service.source = sources[0]
        let storage = try SwiftDataStorage(url: folder.appending(path: "Subsflow.store"))
        try await storage.save(subscription)
        try await storage.save(service)
        #expect(try await open().subscriptions().matching() == [subscription])
        #expect(try await open().usageBasedServices().matching() == [service])
    }

    /// Confirmed before the app applied later Receipts, so when the owner decided what isn't known. The store was
    /// saved long after the first Receipt here and long before the second.
    @Test func receiptsStoredEarlierAreAppliedToAnItemFromAnEarlierVersion() async throws {
        let old = try open(on: "2020-01-06")
        try await old.scan(OneEmail(id: 1), .last(days: 30))
        let finding = try #require(try await old.findings().first)
        var details = slate
        details.renewal = RenewalSchedule(every: RenewalInterval(1, .month), next: CalendarDay("2090-01-05")!)
        let item = SubsflowCore.Subscription(
            details: details, source: ItemSource(mailbox: finding.mailbox, findingID: finding.id))
        try await SwiftDataStorage(url: folder.appending(path: "Subsflow.store")).save(item)
        #expect(try await open().subscriptions()[item.id]?.details == details)

        try await open(on: "2090-01-06", reader: PriceReader(price: 12)).scan(OneEmail(id: 2), .last(days: 30))

        let core = try open(on: "2090-01-06")
        #expect(try await core.subscriptions()[item.id]?.details.price == Money(12, "EUR"))
        #expect(try await core.subscriptions()[item.id]?.details.renewal.next.description == "2090-02-05")
        #expect(try await core.charges().of(item.id).map(\.day.description) == ["2090-01-05", "2020-01-05"])
    }

    @Test func aStoreThatCannotBeOpenedIsAnError() throws {
        try Data("not a folder".utf8).write(to: folder)
        #expect(throws: (any Error).self) { try open() }
    }
}

struct OneEmail: Mailbox {
    var address = "owner@example.com"
    var id = UInt64.max

    func headers(in range: DateInterval) -> [EmailHeader] {
        [
            EmailHeader(
                id: GmailMessageID(id), sender: "Streamly <billing@streamly.example>",
                subject: "Your receipt from Streamly", date: range.end.addingTimeInterval(-86_400))
        ]
    }

    func text(of id: GmailMessageID) -> String? { "You paid €9.99" }
}

struct OneEmailConnector: MailboxConnector {
    func open(_ mailbox: ConnectedMailbox, secret: Secret) -> any Mailbox { OneEmail(address: mailbox.address) }
}

actor CountingReader: ReceiptReader {
    private(set) var reads = 0
    private let kind: ReceiptItem.Kind

    init(kind: ReceiptItem.Kind = .subscription) { self.kind = kind }

    func checkReady() {}

    func read(_ email: Email) -> ReadingResult {
        reads += 1
        return .items([ReceiptItem(service: "Streamly", kind: kind, price: Money(9.99, "EUR"))])
    }
}
