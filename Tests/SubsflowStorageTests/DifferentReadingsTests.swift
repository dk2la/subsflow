import Foundation
import SubsflowCore
import SubsflowStorage
import Testing

/// Two devices that Scan the same emails before they sync, and read them differently or under another spelling of the
/// address.
@Suite final class DifferentReadingsTests {
    private let folder = URL.temporaryDirectory.appending(path: "subsflow-tests-\(UUID().uuidString)")
    private let iCloud = FakeICloud()
    private let phone: FakeICloud.Device
    private let mac: FakeICloud.Device

    init() {
        phone = FakeICloud.Device(in: folder, "phone")
        mac = FakeICloud.Device(in: folder, "mac")
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private let streamly = SubscriptionDetails(
        name: "Streamly", price: Money(9.99, "EUR"),
        renewal: RenewalSchedule(every: RenewalInterval(1, .month), next: CalendarDay("2027-01-25")!),
        category: .entertainment)

    /// Reads the email of the day before `day`.
    private func scan(
        _ device: FakeICloud.Device, as items: [ReceiptItem]?, email: UInt64 = 1, on day: String = "2026-12-26",
        address: String = "owner@example.com"
    ) async throws {
        let now = CalendarDay(day)!.date
        let core = Subsflow(
            reader: FixedReader(result: items.map(ReadingResult.items) ?? .couldNotRead(reason: "Made-up reason.")),
            storage: try device.storage(), now: { now }, timeZone: { .gmt })
        try await core.scan(OneEmail(address: address, id: email), .last(days: 30))
    }

    private func item(_ service: String = "Streamly", _ price: Decimal = 9.99) -> ReceiptItem {
        ReceiptItem(service: service, kind: .subscription, price: Money(price, "EUR"))
    }

    private func sync(phoneIsLast: Bool) throws {
        if phoneIsLast { try iCloud.sync(mac, phone) } else { try iCloud.sync(phone, mac) }
    }

    /// Such as `2026-12-25 9.99`, newest first.
    private func charges(_ core: Subsflow, _ id: UUID) async throws -> [String] {
        try await core.charges().of(id).map { "\($0.day) \($0.amount.amount)" }
    }

    // MARK: Readings

    /// The Mac reads another name, another price or nothing in the same email, and does so last.
    @Test(arguments: ["name", "price", "nothing", "unreadable"], [true, false])
    func aReadingTheOwnerConfirmedStays(other: String, phoneIsLast: Bool) async throws {
        try await scan(phone, as: [item()])
        let core = try phone.open(on: "2026-12-26")
        let id = try await core.confirm(try #require(try await core.findings().first).id, as: streamly).id
        let items: [ReceiptItem]? =
            switch other {
            case "name": [item("Streamly Plus")]
            case "price": [item("Streamly", 99)]
            case "nothing": []
            default: nil
            }
        try await scan(mac, as: items)
        try sync(phoneIsLast: phoneIsLast)

        for device in [phone, mac] {
            let core = try device.open(on: "2026-12-26")
            #expect(try await charges(core, id) == ["2026-12-25 9.99"])
            #expect(try await core.findings().isEmpty)
            #expect(try await core.unreadableReceipts().isEmpty)
        }
    }

    @Test(arguments: [true, false])
    func aReceiptTheOwnerFilledInStays(phoneIsLast: Bool) async throws {
        try await scan(phone, as: nil)
        let core = try phone.open(on: "2026-12-26")
        let id = try await core.confirm(try #require(try await core.unreadableReceipts().first), as: streamly)
        try await scan(mac, as: [item("Streamly Plus")])
        try sync(phoneIsLast: phoneIsLast)

        for device in [phone, mac] {
            let core = try device.open(on: "2026-12-26")
            #expect(try await charges(core, id) == ["2026-12-25 9.99"])
            #expect(try await core.findings().isEmpty)
        }
    }

    /// Each keeps its Charge, and the owner can merge them.
    @Test func whatWasConfirmedOnBothDevicesStaysOnBoth() async throws {
        var ids: [UUID] = []
        for (device, name) in [(phone, "Streamly"), (mac, "Streamly Plus")] {
            try await scan(device, as: [item(name)])
            let core = try device.open(on: "2026-12-26")
            ids.append(try await core.confirm(try #require(try await core.findings().first).id, as: streamly).id)
        }
        try iCloud.sync(phone, mac)
        for device in [phone, mac] {
            let core = try device.open(on: "2026-12-26")
            for id in ids { #expect(try await charges(core, id).count == 1) }
            #expect(try await core.findings().isEmpty)
        }
    }

    @Test func undoingAConfirmationLetsTheLatestReadingCountAgain() async throws {
        try await scan(phone, as: [item()])
        let core = try phone.open(on: "2026-12-26")
        let finding = try #require(try await core.findings().first)
        try await core.confirm(finding.id, as: streamly)
        try await core.undo()
        #expect(try await core.findings() == [finding])
        try iCloud.sync(phone, mac)
        // The owner confirms another reading instead.
        try await scan(mac, as: [item("Streamly Plus")])
        #expect(try await mac.open(on: "2026-12-26").findings() == [finding])
    }

    /// The phone reads a later Receipt as something else than the Mac does. Neither reading was confirmed.
    @Test(arguments: [ReceiptItem.Kind.subscription, .usageBased], [true, false])
    func aReadingThatMatchesATrackedItemCounts(kind: ReceiptItem.Kind, phoneIsLast: Bool) async throws {
        func item(_ name: String) -> ReceiptItem { ReceiptItem(service: name, kind: kind, price: Money(9.99, "EUR")) }
        try await scan(phone, as: [item("Streamly")])
        let core = try phone.open(on: "2026-12-26")
        let finding = try #require(try await core.findings().first)
        let id =
            kind == .subscription
            ? try await core.confirm(finding.id, as: streamly).id
            : try await core.confirm(finding.id, as: UsageBasedServiceDetails(name: "Streamly", category: .work)).id
        try iCloud.sync(phone, mac)
        for (device, name) in [(phone, "Streamly"), (mac, "Streamly Plus")].sorted(by: { a, _ in (a.0 === phone) != phoneIsLast }) {
            try await scan(device, as: [item(name)], email: 2, on: "2027-01-26")
        }
        try sync(phoneIsLast: phoneIsLast)

        for device in [phone, mac] {
            let core = try device.open(on: "2027-01-27")
            #expect(try await core.charges().of(id).map(\.status) == [.confirmed, .confirmed])
            #expect(try await core.findings().isEmpty)
        }
    }

    // MARK: Sender and subject

    /// They are kept only while the owner needs them to recognise the Receipt. Each device forgets its own at its next Scan.
    @Test(arguments: ["read", "filled in", "dismissed"])
    func theSenderAndSubjectAreForgottenOnceTheyAreNotNeeded(because reason: String) async throws {
        try await scan(phone, as: nil)
        try iCloud.exchange(phone)
        #expect(iCloud.holds("billing@streamly.example") && iCloud.holds("Your receipt from Streamly"))

        try await scan(mac, as: reason == "read" ? [item()] : nil)
        try iCloud.sync(phone, mac)
        let core = try mac.open(on: "2026-12-26")
        if let receipt = try await core.unreadableReceipts().first {
            #expect(receipt.subject == "Your receipt from Streamly")
            if reason == "dismissed" { try await core.dismiss(receipt) } else { try await core.confirm(receipt, as: streamly) }
        }
        try iCloud.sync(mac, phone)
        for device in [phone, mac] { try await scan(device, as: [], email: 2, on: "2026-12-27") }
        try iCloud.sync(mac, phone)

        #expect(!iCloud.holds("billing@streamly.example") && !iCloud.holds("Your receipt from Streamly"))
        #expect(try await phone.open(on: "2026-12-27").unreadableReceipts().isEmpty)
    }

    @Test(arguments: ["filled in", "dismissed"])
    func undoingBringsTheSenderAndSubjectBack(from action: String) async throws {
        try await scan(phone, as: nil)
        let core = try phone.open(on: "2026-12-26")
        let receipt = try #require(try await core.unreadableReceipts().first)
        if action == "dismissed" { try await core.dismiss(receipt) } else { try await core.confirm(receipt, as: streamly) }
        try await scan(phone, as: nil, email: 1)
        try await core.undo()
        #expect(try await core.unreadableReceipts() == [receipt])
    }

    // MARK: Dismissing

    /// The phone doesn't know yet that the Mac tracks it.
    @Test(arguments: [true, false], [true, false])
    func dismissingOnOneDeviceKeepsTheChargesOfATrackedItem(phoneIsLast: Bool, confirmsFirst: Bool) async throws {
        for device in [phone, mac] { try await scan(device, as: [item()], email: 1) }
        let core = try mac.open(on: "2026-12-26")
        if confirmsFirst { try await core.confirm(try #require(try await core.findings().first).id, as: streamly) }
        // One more arrives on both.
        for device in [phone, mac] { try await scan(device, as: [item()], email: 2, on: "2027-01-26") }
        let other = try phone.open(on: "2027-01-26")
        try await other.dismiss(try #require(try await other.findings().first))
        if !confirmsFirst { try await core.confirm(try #require(try await core.findings().first).id, as: streamly) }
        try sync(phoneIsLast: phoneIsLast)

        for device in [phone, mac] {
            let core = try device.open(on: "2027-01-26")
            let id = try #require(try await core.subscriptions().matching().first).id
            #expect(try await charges(core, id) == ["2027-01-25 9.99", "2026-12-25 9.99"])
        }
    }

    /// Dismissed before the owner tracked it, so it was never part of it.
    @Test func whatWasDismissedBeforeConfirmingStaysHidden() async throws {
        try await scan(phone, as: [item()], email: 1)
        let core = try phone.open(on: "2026-12-26")
        try await core.dismiss(try #require(try await core.findings().first))
        try await scan(phone, as: [item()], email: 2, on: "2027-01-26")
        let later = try phone.open(on: "2027-01-26")
        let id = try await later.confirm(try #require(try await later.findings().first).id, as: streamly).id
        try await scan(phone, as: [item()], email: 3, on: "2026-11-26")
        try iCloud.sync(phone, mac)
        for device in [phone, mac] {
            #expect(try await charges(try device.open(on: "2027-01-26"), id) == ["2027-01-25 9.99"])
        }
    }

    // MARK: Spellings of one address

    private let spellings = ["o.wner@gmail.com", "owner@googlemail.com"]

    @Test func twoSpellingsOfOneAddressMakeOneFinding() async throws {
        for (device, address) in zip([phone, mac], spellings) {
            try await scan(device, as: [item(), usage], address: address)
        }
        try iCloud.sync(phone, mac)
        for device in [phone, mac] {
            let core = try device.open(on: "2026-12-26")
            #expect(try await core.findings().map(\.receipts.count) == [1, 1])
        }
        let core = try mac.open(on: "2026-12-26")
        let findings = try await core.findings()
        let service = try #require(findings.first { $0.kind == .usageBased })
        let id = try await core.confirm(service.id, as: UsageBasedServiceDetails(name: "Nimbus", category: .work)).id
        #expect(try await core.charges().of(id).count == 1)
        try await core.dismiss(try #require(findings.first { $0.kind == .subscription }))
        try iCloud.sync(phone, mac)
        #expect(try await phone.open(on: "2026-12-26").findings().isEmpty)
    }

    @Test func confirmedUnderTwoSpellingsItIsOneItem() async throws {
        for (device, address) in zip([phone, mac], spellings) {
            try await scan(device, as: [item()], address: address)
            let core = try device.open(on: "2026-12-26")
            try await core.confirm(try #require(try await core.findings().first).id, as: streamly)
        }
        try iCloud.sync(phone, mac)
        for device in [phone, mac] {
            let core = try device.open(on: "2026-12-26")
            let tracked = try await core.subscriptions().matching()
            #expect(tracked.count == 1)
            #expect(try await charges(core, try #require(tracked.first).id).count == 1)
            #expect(try await core.findings().isEmpty)
        }
    }

    /// Tracked and dismissed by an earlier version of the app, which kept the address as it was typed.
    @Test func whatWasStoredUnderAnotherSpellingStillMatches() async throws {
        let address = "o.wner@gmail.com"
        try await scan(phone, as: [item(), usage], address: address)
        let storage = try phone.storage()
        try await storage.save(
            Subscription(
                details: streamly, source: ItemSource(mailbox: address, findingID: "streamly|subscription|\(address)")))
        try await storage.dismiss([
            DismissedReceipt(
                mailbox: address, emailID: GmailMessageID(1), findingID: "nimbus|usageBased|\(address)")
        ])
        let core = try phone.open(on: "2026-12-26")
        #expect(try await core.findings().isEmpty)
        let id = try #require(try await core.subscriptions().matching().first).id
        #expect(try await charges(core, id).count == 1)
    }

    private let usage = ReceiptItem(service: "Nimbus", kind: .usageBased, price: Money(3, "USD"))

    // MARK: In general

    /// The owner decides on the phone and the Mac in turn. Which of them Scans an email first, and whether they have synced
    /// by then, makes no difference.
    @Test(arguments: 0..<8)
    func whichDeviceScansMakesNoDifference(pattern: Int) async throws {
        func outcome(_ scans: [Bool], _ name: String) async throws -> [String] {
            let iCloud = FakeICloud()
            let devices = ["phone", "mac"].map { FakeICloud.Device(in: folder, "\(name)-\($0)") }
            try await scan(devices[0], as: [item()], email: 1)
            let core = try devices[0].open(on: "2026-12-26")
            let id = try await core.confirm(try #require(try await core.findings().first).id, as: streamly).id
            try iCloud.sync(devices[0], devices[1])

            let emails: [(day: String, price: Decimal)] = [("2027-01-26", 12), ("2027-02-22", 13), ("2027-03-27", 14)]
            func read(_ index: Int, on device: FakeICloud.Device) async throws {
                try await scan(device, as: [item("Streamly", emails[index].price)], email: UInt64(index + 2), on: emails[index].day)
            }
            for (index, email) in emails.enumerated() {
                let owner = devices[index % 2]
                if scans[index] { try await read(index, on: owner) }
                let core = try owner.open(on: email.day)
                switch index {
                case 0: try await core.changeState(of: id, to: .trial)
                case 1:
                    var details = try #require(try await core.subscriptions()[id]).details
                    details.renewal.interval = RenewalInterval(2, .month)
                    try await core.edit(id, details)
                default: try await core.changeState(of: id, to: .cancelled)
                }
                // The other one Scans before it has heard of this.
                if !scans[index] { try await read(index, on: devices[1 - index % 2]) }
                try iCloud.sync(devices[index % 2], devices[1 - index % 2])
            }
            var results: Set<[String]> = []
            for device in devices {
                let core = try device.open(on: "2027-04-10")
                let subscription = try #require(try await core.subscriptions()[id])
                let notices = try await core.notices().map { "\($0.day) \($0.kind)" }
                results.insert(["\(subscription.details) \(subscription.state)"] + (try await charges(core, id)) + notices)
            }
            #expect(results.count == 1, "Both devices show the same")
            return try #require(results.first)
        }
        let scans = (0..<3).map { pattern & (1 << $0) != 0 }
        #expect(try await outcome(scans, "a") == outcome([true, true, true], "b"))
    }
}

private struct FixedReader: ReceiptReader {
    let result: ReadingResult
    func checkReady() {}
    func read(_ email: Email) -> ReadingResult { result }
}
