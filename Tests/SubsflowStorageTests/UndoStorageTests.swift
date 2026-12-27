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
            reader: NoReader(), storage: try SwiftDataStorage(url: folder.appending(path: "Subsflow.store")),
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
        let core = Subsflow(reader: NoReader(), storage: storage, now: { clock.now }, timeZone: { .gmt })
        let id = try await core.add(rent(next: "2027-01-31")).id
        try await core.edit(id, rent(next: "2027-01-31", price: 85))
        clock.day = "2027-02-05"
        #expect(try await core.charges().of(id).map(\.amount) == [Money(85, "EUR")])

        try await core.undo()

        #expect(try await open(on: "2027-02-05").charges().of(id).map(\.amount) == [Money(850, "EUR")])
    }

    @Test func anUndoneConfirmationIsExpectedAgain() async throws {
        let core = try open()
        let id = try await core.add(rent(next: "2026-12-31")).id
        let charge = try #require(try await core.charges().of(id).first)
        try await core.confirmCharge(charge.id)
        try await core.undo()
        #expect(try await open().charges().of(id) == [charge])
    }
}

private final class Clock: @unchecked Sendable {
    var day: String
    init(_ day: String) { self.day = day }
    var now: Date { CalendarDay(day)!.date }
}

private struct NoReader: ReceiptReader {
    func checkReady() {}
    func read(_ email: Email) -> ReadingResult { .items([]) }
}
