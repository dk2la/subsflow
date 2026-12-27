import Foundation
import SubsflowCore
import SubsflowStorage
import Testing

/// A merge made on one of two devices that sync, whatever the other one does meanwhile.
@Suite final class MergeSyncTests {
    private let folder = URL.temporaryDirectory.appending(path: "subsflow-tests-\(UUID().uuidString)")
    private let iCloud = FakeICloud()
    private let phone: FakeICloud.Device
    private let mac: FakeICloud.Device

    init() {
        phone = FakeICloud.Device(in: folder, "phone")
        mac = FakeICloud.Device(in: folder, "mac")
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func details(_ name: String, _ amount: Decimal = 10, next: String = "2027-01-12") -> SubscriptionDetails {
        SubscriptionDetails(
            name: name, price: Money(amount, "EUR"),
            renewal: RenewalSchedule(every: RenewalInterval(1, .month), next: CalendarDay(next)!), category: .home)
    }

    /// Adds some on the phone, and syncs.
    private func add(_ names: String...) async throws -> [UUID] {
        var ids: [UUID] = []
        for name in names { ids.append(try await phone.open(on: "2027-01-10").add(details(name)).id) }
        try iCloud.sync(phone, mac)
        return ids
    }

    private func merge(
        _ a: UUID, _ b: UUID, on core: Subsflow, _ choose: (inout SubscriptionMerge) -> Void = { _ in }
    ) async throws -> UUID {
        var merge = try await core.merge(of: a, b)
        choose(&merge)
        return try await core.merge(merge).id
    }

    private func sync(phoneIsLast: Bool) throws {
        if phoneIsLast { try iCloud.sync(mac, phone) } else { try iCloud.sync(phone, mac) }
    }

    @Test func aMergeArrivesWhole() async throws {
        let ids = try await add("Streamly", "Streamly Family")
        try await phone.open(on: "2027-01-10").setReminder(of: ids[1], to: .daysBefore(4))
        let id = try await merge(ids[0], ids[1], on: phone.open(on: "2027-02-20")) {
            $0[.name] = .second
            $0.countsBoth = true
        }
        try iCloud.sync(phone, mac)

        for device in [phone, mac] {
            let core = try device.open(on: "2027-02-20")
            #expect(try await core.subscriptions().matching().map(\.id) == [id])
            let merged = try #require(try await core.subscriptions()[ids[0]])
            #expect(merged.details.name == "Streamly Family")
            #expect(merged.reminders.renewalDays == 4)
            #expect(merged.merged?.ids == MergedSubscriptions(ids, on: CalendarDay("2027-02-20")!).ids)
            #expect(try await core.charges().of(id).count == 4)
        }
    }

    /// The merge is one record, so nothing it needs can arrive later.
    @Test func aMergeIsOneRecord() async throws {
        let ids = try await add("Streamly", "Streamly Family")
        let storage = try phone.storage()
        let before = (try await storage.subscriptions(), try await storage.charges())
        let id = try await merge(ids[0], ids[1], on: phone.core(storage, on: "2027-03-20"))
        #expect(Set(try await storage.subscriptions().filter { $0.id != id }) == Set(before.0))
        #expect(try await storage.charges() == before.1)
    }

    @Test(arguments: [true, false], [0, 1])
    func anEditOfEitherOneMeanwhileBringsNoDuplicate(phoneIsLast: Bool, edited: Int) async throws {
        let ids = try await add("Streamly", "Streamly Family")
        let id = try await merge(ids[0], ids[1], on: phone.open(on: "2027-01-11"))
        try await mac.open(on: "2027-02-20").edit(ids[edited], details("Edited", 12, next: "2027-03-12"))
        try sync(phoneIsLast: phoneIsLast)

        for device in [phone, mac] {
            let core = try device.open(on: "2027-02-20")
            #expect(try await core.subscriptions().matching().map(\.id) == [id])
            // One Charge each for January and February.
            #expect(try await core.charges().of(id).count == 2)
            // The edit was made to the one whose details were kept, or else is in the other one's own record.
            let merged = try #require(try await core.subscriptions()[id])
            #expect(merged.details.price == Money(edited == 0 ? 12 : 10, "EUR"))
            #expect(merged.details.renewal.next == CalendarDay("2027-03-12")!)
        }
    }

    @Test(arguments: [true, false])
    func anEditOfTheMergedOneElsewhereCounts(phoneIsLast: Bool) async throws {
        let ids = try await add("Streamly", "Streamly Family")
        let id = try await merge(ids[0], ids[1], on: phone.open(on: "2027-01-11"))
        try iCloud.sync(phone, mac)
        try await mac.open(on: "2027-01-12").edit(id, details("Edited"))
        try sync(phoneIsLast: phoneIsLast)
        for device in [phone, mac] {
            #expect(try await device.open(on: "2027-01-12").subscriptions().matching().map(\.details.name) == ["Edited"])
        }
    }

    @Test(arguments: [true, false])
    func takingAwayOneOfThemElsewhereKeepsTheMergedOne(phoneIsLast: Bool) async throws {
        let ids = try await add("Streamly", "Streamly Family")
        let id = try await merge(ids[0], ids[1], on: phone.open(on: "2027-01-11"))
        #expect(try await mac.storage().deleteSubscription(ids[0]))
        try sync(phoneIsLast: phoneIsLast)
        for device in [phone, mac] {
            #expect(try await device.open(on: "2027-01-12").subscriptions().matching().map(\.id) == [id])
        }
    }

    @Test(arguments: [true, false])
    func theSameMergeOnBothDevicesIsOne(phoneIsLast: Bool) async throws {
        let ids = try await add("Streamly", "Streamly Family")
        let first = try await merge(ids[0], ids[1], on: phone.open(on: "2027-01-11")) { $0[.name] = .first }
        let second = try await merge(ids[1], ids[0], on: mac.open(on: "2027-01-11")) { $0[.name] = .first }
        #expect(first == second)
        try sync(phoneIsLast: phoneIsLast)
        for device in [phone, mac] {
            let names = try await device.open(on: "2027-01-11").subscriptions().matching().map(\.details.name)
            #expect(names == ["Streamly Family"])
        }
    }

    /// If A is B and B is C, all three are one.
    @Test(arguments: [true, false])
    func mergingOneWithTwoOthersOnTwoDevicesMakesOne(phoneIsLast: Bool) async throws {
        let ids = try await add("A", "B", "C")
        _ = try await merge(ids[0], ids[1], on: phone.open(on: "2027-01-11"))
        let latest = try await merge(ids[1], ids[2], on: mac.open(on: "2027-02-20"))
        try sync(phoneIsLast: phoneIsLast)

        for device in [phone, mac] {
            let core = try device.open(on: "2027-02-20")
            #expect(try await core.subscriptions().matching().map(\.id) == [latest])
            for id in ids { #expect(try await core.subscriptions()[id]?.id == latest) }
            #expect(try await core.charges().of(latest).count == 2)
        }
        // An edit doesn't make the other device's merge permanent.
        try await phone.open(on: "2027-02-21").changeState(of: latest, to: .cancelled)
        #expect(try await phone.storage().deleteSubscription(latest))
        let left = try await phone.open(on: "2027-02-21").subscriptions()
        #expect(left.count(in: nil) == 2)
        #expect(left[ids[2]]?.details.name == "C")
    }

    @Test(arguments: [true, false])
    func undoReachesTheOtherDevice(phoneIsLast: Bool) async throws {
        let ids = try await add("Streamly", "Streamly Family")
        let core = try phone.open(on: "2027-02-20")
        let before = try await core.subscriptions().matching()
        _ = try await merge(ids[0], ids[1], on: core)
        try iCloud.sync(phone, mac)
        try await core.undo()
        try sync(phoneIsLast: phoneIsLast)
        for device in [phone, mac] {
            #expect(try await device.open(on: "2027-02-20").subscriptions().matching() == before)
        }
    }

    /// The second merge is of what the first one made, which another device then takes back.
    @Test func takingBackAnEarlierMergeElsewhereBringsNoDuplicate() async throws {
        let ids = try await add("A", "B", "C")
        let mac = try mac.open(on: "2027-01-11")
        let first = try await merge(ids[0], ids[1], on: mac)
        try iCloud.sync(phone, self.mac)
        let all = try await merge(first, ids[2], on: phone.open(on: "2027-02-20"))
        try await mac.undo()
        try iCloud.sync(phone, self.mac)
        for device in [phone, self.mac] {
            let core = try device.open(on: "2027-02-20")
            #expect(try await core.subscriptions().matching().map(\.id) == [all])
            #expect(try await core.charges().of(all).count == 2)
        }
    }
}
