import Foundation
import SubsflowCore
import SubsflowStorage
import Testing

/// What the owner sees after two devices, each with its own store, have synced.
@Suite final class TwoDeviceTests {
    private let folder = URL.temporaryDirectory.appending(path: "subsflow-tests-\(UUID().uuidString)")
    private let iCloud = FakeICloud()
    private let phone: FakeICloud.Device
    private let mac: FakeICloud.Device
    private let secrets = InMemorySecrets()

    init() {
        phone = FakeICloud.Device(in: folder, "phone")
        mac = FakeICloud.Device(in: folder, "mac")
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func rent(_ amount: Decimal = 850, next: String = "2027-01-31") -> SubscriptionDetails {
        SubscriptionDetails(
            name: "Rent", price: Money(amount, "EUR"),
            renewal: RenewalSchedule(every: RenewalInterval(1, .month), next: CalendarDay(next)!), category: .home)
    }

    @Test(arguments: [true, false])
    func openingAnOfflineDeviceNeverUndoesAnEditMadeElsewhere(phoneIsLast: Bool) async throws {
        let id = try await phone.open(on: "2027-01-10").add(rent()).id
        try iCloud.sync(phone, mac)

        try await mac.open(on: "2027-02-05").edit(id, rent(900, next: "2027-02-28"))
        _ = try await phone.open(on: "2027-02-06").subscriptions()
        if phoneIsLast { try iCloud.sync(mac, phone) } else { try iCloud.sync(phone, mac) }

        for device in [phone, mac] {
            #expect(try await device.open(on: "2027-02-06").subscriptions()[id]?.details == rent(900, next: "2027-02-28"))
        }
    }

    /// iCloud alone would keep whichever arrived last.
    @Test(arguments: [true, false])
    func ofTwoOfflineEditsTheLaterOneWins(phoneIsLast: Bool) async throws {
        let id = try await phone.open(on: "2027-01-10").add(rent()).id
        try iCloud.sync(phone, mac)

        try await phone.open(on: "2027-01-11").edit(id, rent(870))
        try await mac.open(on: "2027-01-11").changeState(of: id, to: .cancelled)
        if phoneIsLast { try iCloud.sync(mac, phone) } else { try iCloud.sync(phone, mac) }

        for device in [phone, mac] {
            let list = try await device.open(on: "2027-01-11").subscriptions()
            #expect(list.count(in: nil) == 1)
            #expect(list[id]?.state == .cancelled)
            #expect(list[id]?.details == rent(850))
        }
    }

    @Test func aChangeMadeAfterSeeingAnotherOneReplacesIt() async throws {
        let id = try await phone.open(on: "2027-01-10").add(rent()).id
        for amount: Decimal in [860, 870, 880, 890] {
            try iCloud.sync(phone, mac)
            let device = amount == 860 || amount == 880 ? mac : phone
            try await device.open(on: "2027-01-10").edit(id, rent(amount))
        }
        try iCloud.sync(phone, mac)
        for device in [phone, mac] {
            #expect(try await device.open(on: "2027-01-10").subscriptions().matching().map(\.details) == [rent(890)])
        }
    }

    @Test(arguments: [true, false])
    func aDeletedSubscriptionIsGoneOnBothDevices(phoneIsLast: Bool) async throws {
        let id = try await phone.open(on: "2027-01-10").add(rent()).id
        try iCloud.sync(phone, mac)

        // The Mac has its own change, so there are two records of this Subscription.
        try await mac.open(on: "2027-01-11").edit(id, rent(870))
        #expect(try await phone.storage().deleteSubscription(id))
        if phoneIsLast { try iCloud.sync(mac, phone) } else { try iCloud.sync(phone, mac) }

        for device in [phone, mac] {
            let core = try device.open(on: "2027-02-11")
            #expect(try await core.subscriptions().count(in: nil) == 0)
            #expect(try await core.charges().of(id) == [])
            await #expect(throws: SubscriptionError.notFound) { try await core.edit(id, self.rent()) }
        }
        #expect(try await mac.storage().deleteSubscription(id) == false)
    }

    @Test(arguments: [true, false])
    func ofTwoOfflineEditsOfAUsageBasedServiceTheLaterOneWins(phoneIsLast: Bool) async throws {
        let id = try await phone.open(on: "2027-01-10").add(UsageBasedServiceDetails(name: "Cloudy", category: .work)).id
        try iCloud.sync(phone, mac)

        try await phone.open(on: "2027-01-11").edit(id, UsageBasedServiceDetails(name: "Earlier", category: .home))
        try await mac.open(on: "2027-01-11").edit(id, UsageBasedServiceDetails(name: "Later", category: .work))
        if phoneIsLast { try iCloud.sync(mac, phone) } else { try iCloud.sync(phone, mac) }

        for device in [phone, mac] {
            let services = try await device.open(on: "2027-01-11").usageBasedServices()
            #expect(services.matching().map(\.details.name) == ["Later"])
        }
    }

    // MARK: Charges

    @Test func bothDevicesAddingTheSameExpectedChargeGivesOne() async throws {
        let id = try await phone.open(on: "2027-01-10").add(rent()).id
        try iCloud.sync(phone, mac)

        // An edit saves what had passed until then, so each device saves its own January Charge.
        for device in [phone, mac] {
            try await device.open(on: "2027-02-05").edit(id, rent(900, next: "2027-02-28"))
        }
        try iCloud.sync(phone, mac)

        for device in [phone, mac] {
            let charges = try await device.open(on: "2027-02-05").charges().of(id)
            #expect(charges.map(\.day.description) == ["2027-01-31"])
            #expect(charges.map(\.amount) == [Money(850, "EUR")])
        }
    }

    /// The other device saves its expected one later, which must not undo the confirmation.
    @Test(arguments: [true, false])
    func aConfirmedChargeWinsOverALaterExpectedOne(phoneIsLast: Bool) async throws {
        let id = try await phone.open(on: "2027-01-10").add(rent()).id
        try iCloud.sync(phone, mac)

        let mine = try phone.open(on: "2027-02-05")
        let january = try #require(try await mine.charges().of(id).first)
        try await mine.confirmCharge(january.id)
        try await mac.open(on: "2027-02-05").edit(id, rent(900, next: "2027-02-28"))
        if phoneIsLast { try iCloud.sync(mac, phone) } else { try iCloud.sync(phone, mac) }

        for device in [phone, mac] {
            let core = try device.open(on: "2027-02-05")
            #expect(try await core.charges().of(id).map(\.status) == [.confirmed])
            #expect(try await core.subscriptions()[id]?.details.price == Money(900, "EUR"))
        }
    }

    @Test func aCancellationMadeElsewhereTakesBackChargesThatWereOnlyExpected() async throws {
        let id = try await phone.open(on: "2027-01-10").add(rent()).id
        try iCloud.sync(phone, mac)
        try await mac.open(on: "2027-01-20").changeState(of: id, to: .cancelled)

        #expect(try await phone.open(on: "2027-02-05").charges().of(id).count == 1)
        try iCloud.sync(mac, phone)

        let core = try phone.open(on: "2027-02-05")
        #expect(try await core.charges().of(id) == [])
        #expect(try await core.subscriptions()[id]?.state == .ended)
    }

    // MARK: Mailboxes and Findings

    private func connected(_ device: FakeICloud.Device, on day: String) throws -> Subsflow {
        let now = CalendarDay(day)!.date
        return Subsflow(
            reader: CountingReader(), storage: try device.storage(), connector: OneEmailConnector(), secrets: secrets,
            now: { now }, timeZone: { .gmt })
    }

    /// The password syncs separately, through iCloud Keychain, which these devices share.
    @Test func aScanElsewhereDoesNotUndoADisconnection() async throws {
        try await connected(phone, on: "2026-12-24").connect("owner@example.com", appPassword: Secret("made up"))
        try iCloud.sync(phone, mac)
        #expect(try await connected(mac, on: "2026-12-24").mailboxes().map(\.address) == ["owner@example.com"])

        let scanning = try connected(mac, on: "2026-12-26")
        try await scanning.scan("owner@example.com", .last(days: 30))
        try await connected(phone, on: "2026-12-25").disconnect("owner@example.com")
        try iCloud.sync(phone, mac)

        for device in [phone, mac] { #expect(try await connected(device, on: "2026-12-26").mailboxes().isEmpty) }
    }

    @Test func aScanOnOneDeviceIsTheLastScanOnBoth() async throws {
        try await connected(phone, on: "2026-12-26").connect("owner@example.com", appPassword: Secret("made up"))
        try iCloud.sync(phone, mac)
        try await connected(mac, on: "2026-12-26").scan("owner@example.com", .last(days: 30))
        try iCloud.sync(phone, mac)
        #expect(
            try await connected(phone, on: "2026-12-26").mailboxes().map(\.lastScan) == [CalendarDay("2026-12-26")!.date])
    }

    /// Neither knows of the other's Scan until they sync.
    @Test(arguments: [true, false])
    func automaticScansOfOneMailboxOnBothDevicesCreateNoDuplicates(phoneIsLast: Bool) async throws {
        let first = try connected(phone, on: "2026-12-24")
        try await first.connect("owner@example.com", appPassword: Secret("made up"))
        try await first.scan("owner@example.com", .last(days: 0))
        try iCloud.sync(phone, mac)

        for device in [phone, mac] {
            let core = try connected(device, on: "2026-12-26")
            for mailbox in try await core.mailboxesDueForScan() { try await core.scan(mailbox.id, isAutomatic: true) }
            try await core.confirm(try #require(try await core.findings().first).id, as: rent())
        }
        if phoneIsLast { try iCloud.sync(mac, phone) } else { try iCloud.sync(phone, mac) }

        for device in [phone, mac] {
            let core = try connected(device, on: "2026-12-26")
            let id = try #require(try await core.subscriptions().matching().first).id
            #expect(try await core.subscriptions().count(in: nil) == 1)
            #expect(try await core.charges().of(id).count == 1)
            #expect(try await core.findings().isEmpty)
            #expect(try await core.mailboxesDueForScan().isEmpty, "A Scan on either device counts")
        }
    }

    @Test func confirmingAFindingOnBothDevicesGivesOneItem() async throws {
        let rent = rent()
        for device in [phone, mac] {
            let core = try device.open(on: "2026-12-26")
            try await core.scan(OneEmail(), .last(days: 30))
            try await core.confirm(try #require(try await core.findings().first).id, as: rent)
        }
        try iCloud.sync(phone, mac)

        for device in [phone, mac] {
            let core = try device.open(on: "2026-12-26")
            let tracked = try await core.subscriptions().matching()
            #expect(tracked.count == 1)
            #expect(try await core.charges().of(try #require(tracked.first).id).map(\.status) == [.confirmed])
            #expect(try await core.findings().isEmpty)
        }
    }

    @Test func confirmingAUsageBasedServiceOnBothDevicesCountsItsChargesOnce() async throws {
        let iCloud = FakeICloud()
        let devices = ["a", "b"].map {
            FakeICloud.Device(in: folder, $0, reader: CountingReader(kind: .usageBased))
        }
        for device in devices {
            let core = try device.open(on: "2026-12-26")
            try await core.scan(OneEmail(), .last(days: 30))
            try await core.confirm(
                try #require(try await core.findings().first).id,
                as: UsageBasedServiceDetails(name: "Nimbus", category: .work))
        }
        try iCloud.sync(devices[0], devices[1])

        for device in devices {
            let core = try device.open(on: "2026-12-26")
            let tracked = try await core.usageBasedServices().matching()
            #expect(tracked.count == 1)
            #expect(try await core.charges().of(try #require(tracked.first).id).count == 1)
        }
    }

    // MARK: Later Receipts

    /// Both track Streamly at 5 EUR, confirmed on 26 December 2026 from a Receipt of the day before.
    private func trackOnBoth() async throws -> UUID {
        let core = try phone.open(on: "2026-12-26")
        try await core.scan(OneEmail(address: "owner@example.com"), .last(days: 30))
        var details = rent(5, next: "2027-01-25")
        details.name = "Streamly"
        let id = try await core.confirm(try #require(try await core.findings().first).id, as: details).id
        try iCloud.sync(phone, mac)
        return id
    }

    /// A Scan of an email from the day before.
    private func scan(_ device: FakeICloud.Device, on day: String, _ price: Decimal, email: UInt64) async throws {
        let now = CalendarDay(day)!.date
        let core = Subsflow(
            reader: PriceReader(price: price), storage: try device.storage(), now: { now }, timeZone: { .gmt })
        try await core.scan(OneEmail(id: email), .last(days: 30))
    }

    @Test(arguments: [true, false])
    func aReceiptReadOnBothDevicesGivesOneChargeAndOneNotice(phoneIsLast: Bool) async throws {
        let id = try await trackOnBoth()
        for device in [phone, mac] {
            try await scan(device, on: "2027-01-26", 12, email: 2)
            // Saves what each has worked out.
            try await device.open(on: "2027-01-26").setReminder(of: id, to: .off)
        }
        if phoneIsLast { try iCloud.sync(mac, phone) } else { try iCloud.sync(phone, mac) }

        for device in [phone, mac] {
            let core = try device.open(on: "2027-01-26")
            #expect(try await core.charges().of(id).map(\.day.description) == ["2027-01-25", "2026-12-25"])
            #expect(try await core.notices().count == 1)
            #expect(try await core.subscriptions()[id]?.details.price == Money(12, "EUR"))
        }

        let macCore = try mac.open(on: "2027-01-27")
        try await macCore.markSeen(try #require(try await macCore.notices().first).id)
        try iCloud.sync(mac, phone)
        for device in [phone, mac] { #expect(try await device.open(on: "2027-01-27").notices().isEmpty) }

        try await macCore.undo()
        try iCloud.sync(mac, phone)
        for device in [phone, mac] { #expect(try await device.open(on: "2027-01-27").notices().count == 1) }
    }

    /// The Mac applies a Receipt while the phone, offline, holds a decision from the same time.
    @Test(arguments: [true, false])
    func aReceiptNeverUndoesWhatTheOwnerDidElsewhere(phoneIsLast: Bool) async throws {
        let id = try await trackOnBoth()
        try await phone.open(on: "2027-01-10").changeState(of: id, to: .cancelled)
        try await scan(mac, on: "2027-01-26", 12, email: 2)
        #expect(try await mac.open(on: "2027-01-26").subscriptions()[id]?.state == .active)
        if phoneIsLast { try iCloud.sync(mac, phone) } else { try iCloud.sync(phone, mac) }

        for device in [phone, mac] {
            let core = try device.open(on: "2027-01-26")
            #expect(try await core.subscriptions()[id]?.state == .ended)
            #expect(try await core.notices().map(\.kind) == [.chargeAfterCancelling(Money(12, "EUR"))])
        }
    }

    // MARK: Scanned emails

    @Test func anEmailScannedOnBothDevicesCountsOnce() async throws {
        for device in [phone, mac] { try await device.open(on: "2026-12-26").scan(OneEmail(), .last(days: 30)) }
        try iCloud.sync(phone, mac)

        for device in [phone, mac] {
            let core = try device.open(on: "2026-12-26")
            #expect(try await core.findings().map(\.receipts.count) == [1])
            #expect(try await core.scan(OneEmail(), .last(days: 30)).alreadyScanned == 1)
        }
    }

    @Test(arguments: [true, false])
    func anEmailOneDeviceCouldReadNeedsNoReview(readableIsFirst: Bool) async throws {
        let blind = FakeICloud.Device(in: folder, "blind", reader: BlindReader())
        for device in readableIsFirst ? [phone, blind] : [blind, phone] {
            try await device.open(on: "2026-12-26").scan(OneEmail(), .last(days: 30))
        }
        #expect(try await blind.open(on: "2026-12-26").unreadableReceipts().count == 1)
        try iCloud.sync(phone, blind)

        for device in [phone, blind] {
            let core = try device.open(on: "2026-12-26")
            #expect(try await core.unreadableReceipts() == [])
            #expect(try await core.findings().map(\.service) == ["Streamly"])
        }
    }

    // MARK: Correcting

    /// The Mac couldn't read the email, and saves its own record of it last.
    @Test(arguments: [true, false])
    func aCorrectedOrFilledInReceiptCountsOnBoth(isFilledIn: Bool) async throws {
        let phone = isFilledIn ? FakeICloud.Device(in: folder, "blind phone", reader: BlindReader()) : phone
        let mac = FakeICloud.Device(in: folder, "blind mac", reader: BlindReader())
        let core = try phone.open(on: "2026-12-26")
        try await core.scan(OneEmail(), .last(days: 30))
        let details = SubscriptionDetails(
            name: "Streamly", price: Money(349, "THB"),
            renewal: RenewalSchedule(every: RenewalInterval(1, .month), next: CalendarDay("2027-01-20")!),
            category: .entertainment)
        if isFilledIn {
            try await core.confirm(try #require(try await core.unreadableReceipts().first), as: details)
        } else {
            try await core.confirm(try #require(try await core.findings().first).id, as: details)
        }
        try await mac.open(on: "2026-12-26").scan(OneEmail(), .last(days: 30))
        try iCloud.sync(phone, mac)

        for device in [phone, mac] {
            let core = try device.open(on: "2026-12-26")
            let id = try #require(try await core.subscriptions().matching().first).id
            #expect(try await core.charges().of(id).map(\.amount) == [Money(349, "THB")])
            #expect(try await core.unreadableReceipts().isEmpty)
            #expect(try await core.findings().isEmpty)
        }
    }

    // MARK: Dismissing

    @Test(arguments: [true, false])
    func aReceiptDismissedOnOneDeviceStaysHiddenOnBoth(phoneIsLast: Bool) async throws {
        // The Mac reads another name in the same email, and does so later.
        let mac = FakeICloud.Device(in: folder, "renaming", reader: RenamingReader())
        for device in [phone, mac] { try await device.open(on: "2026-12-26").scan(OneEmail(), .last(days: 30)) }

        let core = try phone.open(on: "2026-12-26")
        try await core.dismiss(try #require(try await core.findings().first))
        if phoneIsLast { try iCloud.sync(mac, phone) } else { try iCloud.sync(phone, mac) }

        for device in [phone, mac] {
            let core = try device.open(on: "2026-12-26")
            #expect(try await core.findings().isEmpty)
            try await core.scan(OneEmail(), .last(days: 30))
            #expect(try await core.findings().isEmpty)
        }
    }

    @Test func undoingADismissalCountsOnBoth() async throws {
        let core = try phone.open(on: "2026-12-26")
        try await core.scan(OneEmail(), .last(days: 30))
        try await core.dismiss(try #require(try await core.findings().first))
        try iCloud.sync(phone, mac)
        #expect(try await mac.open(on: "2026-12-26").findings().isEmpty)

        try await core.undo()
        try iCloud.sync(phone, mac)

        for device in [phone, mac] {
            #expect(try await device.open(on: "2026-12-26").findings().map(\.receipts.count) == [1])
        }
    }

    // MARK: While the app is open

    @Test(.timeLimit(.minutes(1))) func changesFromAnotherDeviceArriveWhileTheAppIsOpen() async throws {
        let storage = try phone.storage()
        let core = phone.core(storage, on: "2027-01-10")
        let id = try await core.add(rent()).id
        try iCloud.sync(phone, mac)
        #expect(try await core.subscriptions()[id]?.details.price == Money(850, "EUR"))
        try await mac.open(on: "2027-01-10").edit(id, rent(900))
        let added = try await mac.open(on: "2027-01-10").add(rent(20))

        var changes = storage.changes().makeAsyncIterator()
        try iCloud.sync(mac, phone)

        #expect(await changes.next() != nil)
        let list = try await core.subscriptions()
        #expect(list[id]?.details.price == Money(900, "EUR"))
        #expect(list[added.id] == added)
    }
}

struct PriceReader: ReceiptReader {
    let price: Decimal
    func checkReady() {}
    func read(_ email: Email) -> ReadingResult {
        .items([ReceiptItem(service: "Streamly", kind: .subscription, price: Money(price, "EUR"))])
    }
}

private struct BlindReader: ReceiptReader {
    func checkReady() {}
    func read(_ email: Email) -> ReadingResult { .couldNotRead(reason: "Made-up reason.") }
}

private struct RenamingReader: ReceiptReader {
    func checkReady() {}
    func read(_ email: Email) -> ReadingResult { .items([ReceiptItem(service: "Streamly Plus", kind: .subscription)]) }
}
