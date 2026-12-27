import Foundation
import SubsflowCore
import SubsflowStorage
import Testing

/// Undoing on a store on disk, where what was deleted leaves a mark.
@Suite final class UndoStorageTests {
    private let folder = URL.temporaryDirectory.appending(path: "subsflow-tests-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func open(on day: String = "2027-01-10") throws -> Subsflow {
        let now = CalendarDay(day)!.date
        return Subsflow(
            reader: CountingReader(), storage: try SwiftDataStorage(url: folder.appending(path: "Subsflow.store")),
            now: { now }, timeZone: { .gmt })
    }

    private func rent(next: String, price: Decimal = 850) -> SubscriptionDetails {
        SubscriptionDetails(
            name: "Rent", price: Money(price, "EUR"),
            renewal: RenewalSchedule(every: RenewalInterval(1, .month), next: CalendarDay(next)!), category: .home)
    }

    @Test func anUndoneAddIsStillGoneAfterReopening() async throws {
        let core = try open()
        let id = try await core.add(rent(next: "2026-11-20")).id
        #expect(try await core.charges().of(id).count == 2)

        try await core.undo()

        let reopened = try open()
        #expect(try await reopened.subscriptions().matching().isEmpty)
        #expect(try await reopened.charges().of(id).isEmpty)
        await #expect(throws: SubscriptionError.notFound) { try await reopened.changeState(of: id, to: .ended) }
    }

    @Test func anUndoneEditTakesItsChargesWithIt() async throws {
        let core = try open()
        let id = try await core.add(rent(next: "2026-12-31")).id
        let before = try await core.charges().of(id)
        try await core.edit(id, rent(next: "2026-11-15"))
        #expect(try await core.charges().of(id).count == 3)

        try await core.undo()

        #expect(try await open().charges().of(id) == before)
        #expect(try await open().subscriptions()[id]?.details == rent(next: "2027-01-31"))
    }

    /// The same renewal has the same Charge, so one that was deleted has to be able to return.
    @Test func aDeletedChargeReturnsWhenItsRenewalPassesAgain() async throws {
        let core = try open()
        let id = try await core.add(rent(next: "2027-01-31")).id
        let edited = rent(next: "2026-12-31", price: 900)
        try await core.edit(id, edited)
        #expect(try await core.charges().of(id).map(\.amount) == [Money(900, "EUR")])
        try await core.undo()
        #expect(try await core.charges().of(id).isEmpty)

        try await core.edit(id, edited)

        #expect(try await open().charges().of(id).map(\.amount) == [Money(900, "EUR")])
    }

    @Test func aPriceTypedWrongLeavesNoTraceOnRenewalsSince() async throws {
        let storage = try SwiftDataStorage(url: folder.appending(path: "Subsflow.store"))
        let clock = Clock("2027-01-10")
        let core = Subsflow(reader: CountingReader(), storage: storage, now: { clock.now }, timeZone: { .gmt })
        let id = try await core.add(rent(next: "2027-01-31")).id
        try await core.edit(id, rent(next: "2027-01-31", price: 85))
        clock.day = "2027-02-05"
        #expect(try await core.charges().of(id).map(\.amount) == [Money(85, "EUR")])

        try await core.undo()

        #expect(try await open(on: "2027-02-05").charges().of(id).map(\.amount) == [Money(850, "EUR")])
    }

    /// What was deleted has the same ids as what the Finding makes the next time.
    @Test func aFindingCanBeConfirmedAgainAfterUndoing() async throws {
        let core = try open()
        try await core.scan(OneEmail(), .last(days: 100))
        let finding = try #require(try await core.findings().first)
        let confirmed = try await core.confirm(finding.id, as: rent(next: "2027-01-31"))
        let charges = try await core.charges().of(confirmed.id)
        #expect(charges.count == 1)

        try await core.undo()
        #expect(try await open().findings() == [finding])
        #expect(try await open().charges().of(confirmed.id).isEmpty)

        try await core.confirm(finding.id, as: rent(next: "2027-01-31"))
        #expect(try await open().subscriptions()[confirmed.id] == confirmed)
        #expect(try await open().charges().of(confirmed.id) == charges)
    }

    @Test func anUndoneConfirmationIsExpectedAgain() async throws {
        let core = try open()
        let id = try await core.add(rent(next: "2026-12-31")).id
        let charge = try #require(try await core.charges().of(id).first)
        try await core.confirmCharge(charge.id)
        try await core.undo()
        #expect(try await open().charges().of(id) == [charge])
    }

    @Test func anUndoneUsageBasedServiceIsStillGoneAfterReopening() async throws {
        let core = try open()
        let id = try await core.add(UsageBasedServiceDetails(name: "Cloudy", category: .work)).id
        try await core.addCharge(ChargeDetails(amount: Money(5, "USD"), day: CalendarDay("2027-01-09")!), to: id)
        try await core.undo()
        #expect(try await open().charges().of(id).isEmpty)
        try await core.undo()
        #expect(try await open().usageBasedServices().matching().isEmpty)
    }
}

/// Undoing on one of two devices that sync.
@Suite final class UndoOnTwoDevicesTests {
    private let folder = URL.temporaryDirectory.appending(path: "subsflow-tests-\(UUID().uuidString)")
    private let iCloud = FakeICloud()
    private let phone: FakeICloud.Device
    private let mac: FakeICloud.Device

    init() {
        phone = FakeICloud.Device(in: folder, "phone")
        mac = FakeICloud.Device(in: folder, "mac")
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func rent(_ amount: Decimal = 850, next: String) -> SubscriptionDetails {
        SubscriptionDetails(
            name: "Rent", price: Money(amount, "EUR"),
            renewal: RenewalSchedule(every: RenewalInterval(1, .month), next: CalendarDay(next)!), category: .home)
    }

    @Test(arguments: [true, false])
    func anUndoneAddDoesNotReturnFromTheOtherDevice(phoneIsLast: Bool) async throws {
        let core = try phone.open(on: "2027-01-10")
        let id = try await core.add(rent(next: "2026-12-31")).id
        try iCloud.sync(phone, mac)
        #expect(try await mac.open(on: "2027-01-10").charges().of(id).count == 1)

        try await core.undo()
        if phoneIsLast { try iCloud.sync(mac, phone) } else { try iCloud.sync(phone, mac) }

        for device in [phone, mac] {
            #expect(try await device.open(on: "2027-01-10").subscriptions().matching().isEmpty)
            #expect(try await device.open(on: "2027-01-10").charges().of(id).isEmpty)
        }
    }

    /// The Mac changed something else since, on the same day or later.
    @Test(arguments: ["2027-01-10", "2027-01-15"])
    func undoingTakesBackOnlyWhatThatStepChanged(day: String) async throws {
        let core = try phone.open(on: "2027-01-10")
        let id = try await core.add(rent(next: "2027-01-31")).id
        var details = rent(900, next: "2027-01-31")
        details.name = "Flat"
        try await core.edit(id, details)
        try iCloud.sync(phone, mac)

        let other = try mac.open(on: day)
        details.category = .work
        try await other.edit(id, details)
        try await other.setReminder(of: id, to: .daysBefore(3))
        try await other.changeState(of: id, to: .cancelled)
        try iCloud.sync(mac, phone)
        try await core.undo()
        try iCloud.sync(phone, mac)

        for device in [phone, mac] {
            let subscription = try #require(try await device.open(on: "2027-01-20").subscriptions()[id])
            #expect(subscription.details.name == "Rent")
            #expect(subscription.details.price == Money(850, "EUR"))
            #expect(subscription.details.category == .work)
            #expect(subscription.reminders.renewalDays == 3)
            #expect(subscription.state == .cancelled)
        }
    }

    @Test func undoingLeavesAloneWhatWasChangedSince() async throws {
        let core = try phone.open(on: "2027-01-10")
        let id = try await core.add(rent(next: "2027-01-31")).id
        var details = rent(900, next: "2027-01-31")
        details.name = "Flat"
        try await core.edit(id, details)
        let service = try await core.add(UsageBasedServiceDetails(name: "Cloudy", category: .work)).id
        try await core.edit(service, UsageBasedServiceDetails(name: "Nimbus", category: .home))
        try iCloud.sync(phone, mac)

        let other = try mac.open(on: "2027-01-11")
        details = rent(950, next: "2027-01-31")
        details.name = "House"
        try await other.edit(id, details)
        try await other.edit(service, UsageBasedServiceDetails(name: "Nimbus", category: .aiTools))
        try iCloud.sync(mac, phone)
        try await core.undo()
        #expect(
            try await core.usageBasedServices()[service]?.details
                == UsageBasedServiceDetails(name: "Cloudy", category: .aiTools))
        for _ in 1...2 { try await core.undo() }
        #expect(try await core.subscriptions()[id]?.details == details)
    }

    /// The phone took the Charge back. When its renewal passes after all, the Mac can still save it.
    @Test func aChargeTakenBackOnOneDeviceCanReturnOnTheOther() async throws {
        let core = try phone.open(on: "2027-01-10")
        let id = try await core.add(rent(next: "2027-01-31")).id
        try await core.edit(id, rent(900, next: "2026-12-31"))
        try await core.changeState(of: id, to: .cancelled)  // Saves the Charge of 31 December.
        for _ in 1...2 { try await core.undo() }
        try iCloud.sync(phone, mac)
        #expect(try await mac.open(on: "2027-01-10").charges().of(id).isEmpty)

        try await mac.open(on: "2027-01-11").edit(id, rent(870, next: "2026-12-31"))
        try await mac.open(on: "2027-01-11").edit(id, rent(880, next: "2027-01-31"))
        try iCloud.sync(mac, phone)

        for device in [phone, mac] {
            let charges = try await device.open(on: "2027-01-11").charges().of(id)
            #expect(charges.map(\.amount) == [Money(870, "EUR")])
        }
    }
}

private final class Clock: @unchecked Sendable {
    var day: String
    init(_ day: String) { self.day = day }
    var now: Date { CalendarDay(day)!.date }
}
