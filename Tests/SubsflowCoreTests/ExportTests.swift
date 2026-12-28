import Foundation
import SubsflowCore
import Testing

/// The CSV files the owner can take their data elsewhere with.
@Suite struct ExportTests {
    private let clock = FakeClock("2027-01-10")
    private let core: Subsflow

    init() { core = clock.core() }

    /// The lines of an export without its header.
    private func lines(_ export: Export) async throws -> [String] {
        let text = String(decoding: try await core.export(export), as: UTF8.self)
        return text.components(separatedBy: "\r\n").dropFirst().dropLast().map { $0 }
    }

    /// The name as it is written in the export.
    private func exported(name: String) async throws -> String? {
        try await core.add(UsageBasedServiceDetails(name: name, category: .work))
        let suffix = ",,,,,,,Work,"
        return try await lines(.items).first.map { $0.hasSuffix(suffix) ? String($0.dropLast(suffix.count)) : $0 }
            .map { String($0.dropFirst("Usage-based Service,".count)) }
    }

    @Test func itemsHaveAHeaderAndEveryDetail() async throws {
        try await core.add(
            .sample("Rent", price: Money(850, "EUR"), every: .init(1, .month), next: "2027-01-31", category: .home))
        try await core.add(UsageBasedServiceDetails(name: "Nimbus Cloud", category: .aiTools))

        let text = String(decoding: try await core.export(.items), as: UTF8.self)

        #expect(
            text == "\u{FEFF}Kind,Name,State,Price,Currency,Interval,Next renewal,Last usable day,Category,Mailbox\r\n"
                + "Subscription,Rent,Active,850,EUR,1 month,2027-01-31,,Home,\r\n"
                + "Usage-based Service,Nimbus Cloud,,,,,,,AI Tools,\r\n")
    }

    /// One date means something else in each state, so it is only given where its column says what it is.
    @Test func aDateIsOnlyGivenForWhatItMeans() async throws {
        for state in SubscriptionState.allCases {
            try await core.add(
                .sample(price: Money(Decimal(string: "1234.5")!, "USD"), every: .init(6, .week)), state: state)
        }
        #expect(
            Set(try await lines(.items)) == [
                "Subscription,Rent,Trial,1234.5,USD,6 weeks,2027-01-31,,Home,",
                "Subscription,Rent,Active,1234.5,USD,6 weeks,2027-01-31,,Home,",
                "Subscription,Rent,Cancelled,1234.5,USD,6 weeks,,2027-01-31,Home,",
                "Subscription,Rent,Ended,1234.5,USD,6 weeks,,,Home,",
            ])
    }

    @Test func chargesAreExportedNewestFirst() async throws {
        let rent = try await core.add(.sample("Rent", price: Money(850, "EUR"), next: "2027-01-31")).id
        let cloud = try await core.add(UsageBasedServiceDetails(name: "Nimbus, Inc.", category: .work)).id
        try await core.addCharge(
            ChargeDetails(amount: Money(Decimal(string: "0.375")!, "KWD"), day: .on("2027-01-09")), to: cloud)
        clock.set("2027-03-01")
        let first = try #require(try await core.charges().of(rent).last)
        try await core.confirmCharge(first.id)

        let text = String(decoding: try await core.export(.charges), as: UTF8.self)

        #expect(
            text == "\u{FEFF}Date,Kind,Name,Amount,Currency,Status,Category,Mailbox\r\n"
                + "2027-02-28,Subscription,Rent,850,EUR,Expected,Home,\r\n"
                + "2027-01-31,Subscription,Rent,850,EUR,Confirmed,Home,\r\n"
                + "2027-01-09,Usage-based Service,\"Nimbus, Inc.\",0.375,KWD,Confirmed,Work,\r\n")
    }

    @Test func whatAScanFoundSaysInWhichMailbox() async throws {
        let storage = InMemoryStorage()
        let source = ItemSource(mailbox: "owner@example.com", findingID: "made-up")
        let rent = Subscription(details: .sample("Rent", next: "2027-01-31"), source: source)
        let cloud = UsageBasedService(details: .init(name: "Nimbus", category: .work), source: source)
        await storage.save(rent)
        await storage.save(cloud)
        await storage.save(
            Charge(id: "1", itemID: cloud.id, day: .on("2027-01-09"), amount: Money(5, "EUR"), status: .confirmed))
        let core = clock.core(storage)

        let items = String(decoding: try await core.export(.items), as: UTF8.self)
        let charges = String(decoding: try await core.export(.charges), as: UTF8.self)

        #expect(items.contains("Subscription,Rent,Active,850,EUR,1 month,2027-01-31,,Home,owner@example.com\r\n"))
        #expect(items.contains("Usage-based Service,Nimbus,,,,,,,Work,owner@example.com\r\n"))
        #expect(charges.hasSuffix("\r\n2027-01-09,Usage-based Service,Nimbus,5,EUR,Confirmed,Work,owner@example.com\r\n"))
    }

    /// The first thing asked of the core may be an export.
    @Test func renewalsMissedSinceTheLastTimeAreAccountedFor() async throws {
        try await core.add(.sample("Rent", next: "2027-01-31"))
        clock.set("2027-02-10")
        #expect(try await lines(.items) == ["Subscription,Rent,Active,850,EUR,1 month,2027-02-28,,Home,"])
        #expect(try await lines(.charges).count == 1)
    }

    @Test func nothingTrackedGivesOnlyTheHeader() async throws {
        #expect(try await lines(.items).isEmpty)
        #expect(try await lines(.charges).isEmpty)
    }

    // MARK: Names

    @Test(arguments: [
        ("Tom, Dick & Co", "\"Tom, Dick & Co\""),
        ("The \"Best\" Gym", "\"The \"\"Best\"\" Gym\""),
        ("Яндекс Плюс", "Яндекс Плюс"),
        ("ทรูไอดี", "ทรูไอดี"),
        ("Élan 音楽 🎧", "Élan 音楽 🎧"),
        ("Two\r\nlines\there", "Two lines here"),
    ])
    func aNameStaysReadable(name: String, cell: String) async throws {
        #expect(try await exported(name: name) == cell)
    }

    /// A spreadsheet app would run these. The apostrophe makes them text.
    @Test(arguments: [
        ("=1+1", "'=1+1"),
        ("+1", "'+1"),
        ("-1", "'-1"),
        ("@SUM(A1)", "'@SUM(A1)"),
        ("\u{2060}=1+1", "'\u{2060}=1+1"),
        ("＝1+1", "'＝1+1"),
        ("=\u{338}1", "'=\u{338}1"),
        ("=HYPERLINK(\"https://streamly.example\",\"Pay\")",
            "\"'=HYPERLINK(\"\"https://streamly.example\"\",\"\"Pay\"\")\""),
        // Spreadsheet apps in much of Europe split at semicolons instead.
        ("Gym;=1+1", "\"Gym;'=1+1\""),
        ("Gym; =1+1", "\"Gym;' =1+1\""),
    ])
    func aNameCannotBeAFormula(name: String, cell: String) async throws {
        #expect(try await exported(name: name) == cell)
    }

    @Test(arguments: ["Disney+", "7-Eleven", "me@home", "A=B", "Rock & Roll - Live", "O'Neill"])
    func anOrdinaryNameIsLeftAlone(name: String) async throws {
        #expect(try await exported(name: name) == name)
    }
}
