import Foundation
import SubsflowCore
import Testing

/// What later Receipts do to an item that the owner has confirmed.
@Suite struct ReceiptUpdateTests {
    private let mail = FakeMail()
    private var core: Subsflow { mail.core }
    private let monthly = RenewalInterval(1, .month)

    /// Tracks Streamly at 9.99 EUR from its Receipt of 5 December 2026. Today is 26 December.
    private func track(
        every interval: RenewalInterval = RenewalInterval(1, .month), next: String = "2027-01-05"
    ) async throws -> UUID {
        try await mail.receive(.receipt("2026-12-05", every: interval))
        let finding = try #require(try await core.findings().first)
        return try await core.confirm(finding.id, as: .streamly(every: interval, next: next)).id
    }

    private func trial(ending next: String = "2027-01-02") async throws -> UUID {
        try await mail.receive(.receipt("2026-12-26", isTrial: true))
        let finding = try #require(try await core.findings().first)
        return try await core.confirm(finding.id, as: .streamly(next: next), state: .trial).id
    }

    /// Such as `2026-12-05 9.99 EUR confirmed`, newest first.
    private func history(_ id: UUID) async throws -> [String] { try await mail.history(id) }

    private func current(_ id: UUID) async throws -> SubsflowCore.Subscription {
        try #require(try await core.subscriptions()[id])
    }

    private func next(_ id: UUID) async throws -> String { try await current(id).details.renewal.next.description }

    // MARK: Charges and renewals

    @Test func aReceiptConfirmsTheRenewalAndMovesTheNextOne() async throws {
        let id = try await track()
        mail.clock.set("2027-01-05")
        try await mail.receive(.receipt("2027-01-05"))

        #expect(try await history(id) == ["2027-01-05 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        #expect(try await next(id) == "2027-02-05")
        #expect(try await core.findings().isEmpty)
        #expect(try await core.notices().isEmpty)
    }

    @Test func aLateReceiptConfirmsTheExpectedCharge() async throws {
        let id = try await track()
        mail.clock.set("2027-01-10")
        let expected = try #require(try await core.charges().of(id).first)
        #expect(expected.status == .expected)

        try await mail.receive(.receipt("2027-01-08"))

        #expect(try await history(id) == ["2027-01-08 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        #expect(try await core.charges().of(id).first?.id == expected.id)
        #expect(try await next(id) == "2027-02-05")
    }

    /// The owner's edit saves what was expected until then.
    @Test func aLateReceiptConfirmsAnExpectedChargeThatWasSaved() async throws {
        let id = try await track()
        mail.clock.set("2027-01-10")
        var details = try await current(id).details
        details.price = Money(10, "EUR")
        try await core.edit(id, details)
        #expect(await mail.storage.charges().map(\.status).contains(.expected))
        try await mail.receive(.receipt("2027-01-06", 11))
        #expect(try await history(id) == ["2027-01-06 11 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        #expect(try await next(id) == "2027-02-05")
    }

    @Test func aReceiptForAChargeTheOwnerConfirmedAddsNoSecondOne() async throws {
        let id = try await track()
        mail.clock.set("2027-01-10")
        try await core.confirmCharge(try #require(try await core.charges().of(id).first).id)
        try await mail.receive(.receipt("2027-01-06"))
        #expect(try await history(id) == ["2027-01-06 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
    }

    /// The furthest a Receipt can be from the renewal of 5 or 1 January, and one day more.
    @Test(arguments: [
        (RenewalInterval(1, .month), "2027-01-05", "2026-12-29", "2026-12-28"),
        (RenewalInterval(1, .month), "2027-01-05", "2027-01-12", "2027-01-13"),
        (RenewalInterval(1, .year), "2027-02-20", "2027-02-06", "2027-02-05"),
        (RenewalInterval(1, .year), "2027-02-20", "2027-03-06", "2027-03-07"),
        (RenewalInterval(3, .month), "2027-02-20", "2027-02-06", "2027-02-05"),
        (RenewalInterval(2, .week), "2027-02-20", "2027-02-23", "2027-02-24"),
        (RenewalInterval(1, .week), "2027-02-20", "2027-02-21", "2027-02-22"),
        (RenewalInterval(1, .day), "2027-02-20", "2027-02-20", "2027-02-21"),
    ])
    func aReceiptNearTheRenewalDayIsForThatRenewal(
        interval: RenewalInterval, renewal: String, near: String, far: String
    ) async throws {
        for (day, matches) in [(near, true), (far, false)] {
            let test = ReceiptUpdateTests()
            let id = try await test.track(every: interval, next: renewal)
            test.mail.clock.set(day)
            try await test.mail.receive(.receipt(day, every: interval))
            let charge = try #require(try await test.core.charges().of(id).first { $0.day == .on(day) })
            #expect((charge.id == Charge.renewalID(of: id, on: .on(renewal))) == matches, "\(day)")
        }
    }

    /// Such as after changing to another payment day with the provider.
    @Test func aReceiptFarFromTheRenewalDayMovesTheSchedule() async throws {
        let id = try await track()
        mail.clock.set("2027-01-20")
        try await mail.receive(.receipt("2027-01-20"))
        #expect(try await next(id) == "2027-02-20")
        #expect(try await history(id).first == "2027-01-20 9.99 EUR confirmed")
    }

    @Test func anInvoiceAndItsPaymentAreOneCharge() async throws {
        let id = try await track()
        mail.clock.set("2027-01-07")
        try await mail.receive(.receipt("2027-01-04"), .receipt("2027-01-06"))
        #expect(try await history(id) == ["2027-01-06 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        #expect(try await next(id) == "2027-02-05")
    }

    @Test func anotherAmountDaysLaterIsAnotherCharge() async throws {
        let id = try await track()
        mail.clock.set("2027-01-08")
        try await mail.receive(.receipt("2027-01-04"), .receipt("2027-01-05", 3))
        #expect(
            try await history(id) == [
                "2027-01-05 3 EUR confirmed", "2027-01-04 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed",
            ])
    }

    @Test func olderReceiptsOnlyExtendTheHistory() async throws {
        let id = try await track()
        mail.clock.set("2027-01-06")
        try await mail.receive(.receipt("2027-01-05", 12))
        let before = try await current(id)
        let notices = try await core.notices()

        try await mail.receive(.receipt("2026-11-05", 7), .receipt("2026-10-05", 6, every: .init(1, .year)))

        #expect(try await current(id) == before)
        #expect(try await core.notices() == notices)
        #expect(
            try await history(id) == [
                "2027-01-05 12 EUR confirmed", "2026-12-05 9.99 EUR confirmed", "2026-11-05 7 EUR confirmed",
                "2026-10-05 6 EUR confirmed",
            ])
    }

    /// Whichever way a Scan is split, or whatever the owner saves in between.
    @Test(arguments: [[0, 1, 2], [2, 1, 0], [1, 2, 0]], [true, false])
    func theOrderOfScansMakesNoDifference(order: [Int], savesInBetween: Bool) async throws {
        let id = try await track()
        mail.clock.set("2027-04-10")
        let receipts: [ReceiptItem] = [
            .receipt("2027-01-06"), .receipt("2027-02-04", 11), .receipt("2027-04-06", 12),
        ]
        for index in order {
            try await mail.receive(receipts[index])
            if savesInBetween { try await core.setReminder(of: id, to: .off) }
        }
        #expect(
            try await history(id) == [
                "2027-04-06 12 EUR confirmed", "2027-03-05 11 EUR expected", "2027-02-04 11 EUR confirmed",
                "2027-01-06 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed",
            ])
        #expect(try await next(id) == "2027-05-05")
        #expect(try await current(id).details.price == Money(12, "EUR"))
        #expect(try await core.notices().count == 2)
    }

    @Test func aRenewalThatIsOnlyAnnouncedWaitsForItsDay() async throws {
        let id = try await track()
        try await mail.receive(.receipt("2027-01-05", 12), on: "2026-12-26")
        #expect(try await history(id).count == 1)
        #expect(try await core.notices().isEmpty)
        mail.clock.set("2027-01-05")
        #expect(try await history(id).count == 1)
        mail.clock.set("2027-01-06")
        #expect(try await history(id).first == "2027-01-05 12 EUR expected")
        #expect(try await core.notices().count == 1)
        #expect(try await current(id).details.price == Money(12, "EUR"))
        try await mail.receive(.receipt("2027-01-05", 12))
        #expect(try await history(id).first == "2027-01-05 12 EUR confirmed")
    }

    // MARK: Price changes

    @Test func aPriceChangeIsAppliedAndFlagged() async throws {
        let id = try await track()
        mail.clock.set("2027-01-05")
        try await mail.receive(.receipt("2027-01-05", 11.99))

        #expect(try await current(id).details.price == Money(11.99, "EUR"))
        let notice = try #require(try await core.notices().first)
        #expect(notice.subscriptionID == id)
        #expect(notice.day == .on("2027-01-05"))
        #expect(
            notice.kind
                == .priceChange(
                    from: .init(price: Money(9.99, "EUR"), interval: monthly),
                    to: .init(price: Money(11.99, "EUR"), interval: monthly)))
    }

    @Test func aPriceChangeStaysUntilTheOwnerHasSeenIt() async throws {
        let id = try await track()
        mail.clock.set("2027-02-06")
        try await mail.receive(.receipt("2027-01-05", 11.99), .receipt("2027-02-05", 11.99))
        // Saving something else doesn't hide it.
        try await core.setReminder(of: id, to: .off)
        try await core.changeState(of: id, to: .cancelled)
        let notices = try await core.notices()
        #expect(notices.count == 1)

        try await core.markSeen(notices[0].id)
        #expect(try await core.notices().isEmpty)
        #expect(try await current(id).details.price == Money(11.99, "EUR"))

        try await core.changeState(of: id, to: .active)
        mail.clock.set("2027-03-05")
        try await mail.receive(.receipt("2027-03-05", 14))
        #expect(try await core.notices().map(\.day) == [.on("2027-03-05")])
    }

    @Test func aPriceTheOwnerSetBeatsReceiptsThatSayTheSameAsBefore() async throws {
        let id = try await track()
        mail.clock.set("2026-12-28")
        try await core.edit(id, .streamly(12))
        mail.clock.set("2027-02-06")
        try await mail.receive(.receipt("2027-01-05"))
        #expect(try await current(id).details.price == Money(12, "EUR"))
        #expect(try await core.notices().isEmpty)

        try await mail.receive(.receipt("2027-02-05", 13))
        #expect(try await current(id).details.price == Money(13, "EUR"))
        #expect(try await core.notices().count == 1)
    }

    @Test func aReceiptFromBeforeAnEditNeverUndoesIt() async throws {
        let id = try await track()
        mail.clock.set("2027-01-10")
        try await core.edit(id, .streamly(12, every: .init(1, .year), next: "2027-06-01"))

        try await mail.receive(.receipt("2027-01-05", 11, every: .init(1, .week)))

        #expect(try await current(id).details == .streamly(12, every: .init(1, .year), next: "2027-06-01"))
        #expect(try await history(id).first == "2027-01-05 11 EUR confirmed")
        #expect(try await core.notices().isEmpty)
    }

    @Test func changingSomethingElseDoesNotHoldBackAReceipt() async throws {
        let id = try await track()
        mail.clock.set("2027-01-10")
        var details = try await current(id).details
        details.name = "Streamly for the family"
        try await core.edit(id, details)
        try await mail.receive(.receipt("2027-01-05", 11))
        #expect(try await current(id).details.name == "Streamly for the family")
        #expect(try await current(id).details.price == Money(11, "EUR"))
    }

    @Test func changingToYearlyPaymentChangesTheInterval() async throws {
        let id = try await track()
        mail.clock.set("2027-01-05")
        try await mail.receive(.receipt("2027-01-05", 99, every: .init(1, .year)))
        try await core.setReminder(of: id, to: .off)
        #expect(try await next(id) == "2028-01-05")
        #expect(try await current(id).details.renewal.interval == RenewalInterval(1, .year))
        #expect(
            try await core.notices().map(\.kind) == [
                .priceChange(
                    from: .init(price: Money(9.99, "EUR"), interval: monthly),
                    to: .init(price: Money(99, "EUR"), interval: .init(1, .year)))
            ])
    }

    /// The reader makes the same mistake again.
    @Test func anIntervalTheOwnerCorrectedStays() async throws {
        try await mail.receive(.receipt("2026-12-05"))
        let finding = try #require(try await core.findings().first)
        let id = try await core.confirm(finding.id, as: .streamly(every: .init(3, .month), next: "2027-03-05")).id
        mail.clock.set("2027-03-05")
        try await mail.receive(.receipt("2027-03-05"))
        #expect(try await current(id).details.renewal.interval == RenewalInterval(3, .month))
        #expect(try await next(id) == "2027-06-05")
    }

    // MARK: Cancelled and Trial

    @Test(arguments: [SubscriptionState.cancelled, .ended])
    func aChargeAfterCancellingWarnsUntilSeen(state: SubscriptionState) async throws {
        let id = try await track()
        mail.clock.set("2026-12-30")
        try await core.changeState(of: id, to: state)
        mail.clock.set("2027-01-20")
        try await mail.receive(.receipt("2027-01-05"))

        let notice = try #require(try await core.notices().first)
        #expect(notice.kind == .chargeAfterCancelling(Money(9.99, "EUR")))
        #expect(notice.link.absoluteString.contains("mail.google.com"))
        #expect(try await current(id).state == .ended)
        #expect(try await history(id).first == "2027-01-05 9.99 EUR confirmed")

        try await core.markSeen(notice.id)
        #expect(try await core.notices().isEmpty)
        #expect(try await history(id).count == 2)
    }

    /// What it paid for stays usable, as if it had been found before the owner cancelled.
    @Test(arguments: [("2026-12-26", "2027-01-26"), ("2026-12-30", "2027-02-05")])
    func aChargeFromBeforeCancellingIsNoWarning(day: String, lastDay: String) async throws {
        let id = try await track()
        mail.clock.set("2026-12-30")
        try await core.changeState(of: id, to: .cancelled)
        try await mail.receive(.receipt(day))
        #expect(try await core.notices().isEmpty)
        #expect(try await current(id).state == .cancelled)
        #expect(try await next(id) == lastDay)
    }

    @Test func aSubscriptionTakenUpAgainExpectsNothingForTheTimeInBetween() async throws {
        let id = try await track()
        try await core.changeState(of: id, to: .cancelled)
        mail.clock.set("2027-06-15")
        try await core.changeState(of: id, to: .active)
        try await mail.receive(.receipt("2027-01-20"))
        #expect(try await history(id) == ["2027-01-20 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        #expect(try await next(id) == "2027-07-05")
        #expect(try await core.notices().isEmpty)
    }

    /// The Trial ends on 2 January. A Receipt two weeks later means that it renews on another day.
    @Test(arguments: [("2027-01-02", "2027-02-02"), ("2026-12-28", "2027-02-02"), ("2027-01-15", "2027-02-15")])
    func aPaidReceiptTurnsATrialActive(day: String, next: String) async throws {
        let id = try await trial()
        mail.clock.set(day)
        try await mail.receive(.receipt(day, 12))
        #expect(try await current(id).state == .active)
        #expect(try await history(id).first == "\(day) 12 EUR confirmed")
        #expect(try await core.notices().count == 1)
        #expect(try await self.next(id) == next)
    }

    @Test func anotherTrialReceiptChangesNothing() async throws {
        let id = try await trial()
        let before = try await current(id)
        mail.clock.set("2026-12-30")
        try await mail.receive(.receipt("2026-12-30", 20, isTrial: true), .receipt("2026-12-30", 0))
        #expect(try await current(id) == before)
        #expect(try await history(id) == [])
        #expect(try await core.notices().isEmpty)
    }

    // MARK: Undo

    /// The edited dates are near the Receipts too, so that a Charge saved for one of them could stay behind.
    @Test func undoingAnEditKeepsWhatReceiptsAddedSince() async throws {
        let id = try await track()
        let core = core
        try await core.edit(id, .streamly(20, next: "2027-01-09"))
        mail.clock.set("2027-01-10")
        try await mail.receive(.receipt("2027-01-05", 12))
        #expect(await core.undoable?.kind == .edited)
        try await core.changeState(of: id, to: .cancelled)

        try await core.undo()
        try await core.undo()

        #expect(try await history(id) == ["2027-01-05 12 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        #expect(try await current(id).details == .streamly(12, next: "2027-02-05"))
        #expect(try await core.notices().map(\.kind).count == 1)
    }

    @Test func undoingACancellationTakesBackItsWarning() async throws {
        let id = try await track()
        let core = core
        try await core.changeState(of: id, to: .cancelled)
        mail.clock.set("2027-01-10")
        try await mail.receive(.receipt("2027-01-05"))
        #expect(try await core.notices().count == 1)

        try await core.undo()

        #expect(try await core.notices().isEmpty)
        #expect(try await current(id).state == .active)
        #expect(try await next(id) == "2027-02-05")
        #expect(try await history(id).count == 2)
    }

    @Test func undoingAConfirmationKeepsTheReceiptFoundSince() async throws {
        let id = try await track()
        mail.clock.set("2027-01-10")
        let core = core
        try await core.confirmCharge(try #require(try await core.charges().of(id).first).id)
        try await mail.receive(.receipt("2027-01-06", 11))
        try await core.undo()
        #expect(try await history(id).first == "2027-01-06 11 EUR confirmed")
        #expect(await core.undoable == nil)
    }

    @Test func aNoticeMarkedAsSeenByMistakeReturns() async throws {
        let id = try await track()
        mail.clock.set("2027-01-05")
        try await mail.receive(.receipt("2026-12-30", 11), .receipt("2027-01-05", 12))
        let core = core
        let notices = try await core.notices()
        #expect(notices.count == 2)
        #expect(await core.undoable == nil)
        try await core.markSeen(notices.map(\.id))
        #expect(try await core.notices().isEmpty)
        #expect(try await core.undo() == UndoableChange(.sawNotice, [id]))
        #expect(try await core.notices() == notices)
    }

    // MARK: Missing details

    @Test func aReceiptWithoutAPriceConfirmsARenewalAtTheKnownOne() async throws {
        let id = try await track()
        mail.clock.set("2027-01-06")
        try await mail.receive(.receipt("2027-01-06", nil, every: nil))
        #expect(try await history(id).first == "2027-01-06 9.99 EUR confirmed")
        #expect(try await next(id) == "2027-02-05")
        #expect(try await current(id).details.price == Money(9.99, "EUR"))
    }

    /// It may only announce the renewal, or confirm a cancellation.
    @Test(arguments: ["2027-01-03", "2027-01-20"])
    func aReceiptWithoutAPriceIsNoChargeOnAnotherDay(day: String) async throws {
        let id = try await track()
        mail.clock.set("2027-01-20")
        try await mail.receive(.receipt(day, nil))
        #expect(try await history(id).first == "2027-01-05 9.99 EUR expected")
        #expect(try await next(id) == "2027-02-05")
    }

    // MARK: Time zones

    /// It is late in the evening of 20 January in UTC, and already the 21st in Tokyo.
    @Test func devicesInDifferentTimeZonesGetOneCharge() async throws {
        let id = try await track()
        let evening = CalendarDay.on("2027-01-20").date.addingTimeInterval(11 * 3600)
        try await mail.receive(
            ReceiptItem(
                service: "Streamly", kind: .subscription, price: Money(9.99, "EUR"), date: evening, renewal: monthly))
        for zone in ["Asia/Tokyo", "UTC", "America/Los_Angeles"] {
            let core = Subsflow(
                reader: FakeReader(), storage: mail.storage, now: { evening.addingTimeInterval(86_400) },
                timeZone: { TimeZone(identifier: zone)! })
            // Saves the Charge this device has worked out.
            try await core.setReminder(of: id, to: .off)
            #expect(try await core.charges().of(id).filter { $0.status == .confirmed }.count == 2)
            #expect(try await core.subscriptions()[id]?.details.renewal.next == .on("2027-02-20"))
        }
    }

    // MARK: Which item

    @Test func theSameServiceInAnotherMailboxIsAFinding() async throws {
        let id = try await track()
        mail.clock.set("2027-01-05")
        try await mail.receive(.receipt("2027-01-05", 50), in: "work@example.com")
        #expect(try await core.findings().map(\.mailbox) == ["work@example.com"])
        #expect(try await current(id).details.price == Money(9.99, "EUR"))
        #expect(try await history(id).first == "2026-12-05 9.99 EUR confirmed")
    }

    @Test func anItemWithTwoSourcesIsUpdatedFromBothMailboxes() async throws {
        let id = try await track()
        try await mail.receive(.receipt("2026-12-20"), in: "work@example.com")
        let other = try #require(try await core.findings().first)
        var merged = try await current(id)
        merged.sources.append(ItemSource(mailbox: other.mailbox, findingID: other.id))
        await mail.storage.save(merged)
        #expect(try await core.findings().isEmpty)

        mail.clock.set("2027-02-20")
        try await mail.receive(.receipt("2027-01-20", 11), in: "work@example.com")
        try await mail.receive(.receipt("2027-02-20", 12))
        #expect(try await current(id).details.price == Money(12, "EUR"))
        #expect(try await history(id).prefix(2) == ["2027-02-20 12 EUR confirmed", "2027-01-20 11 EUR confirmed"])
        #expect(try await core.findings().isEmpty)
    }

    @Test func aUsageBasedServiceGetsEveryNewCharge() async throws {
        try await mail.receive(.receipt("2026-12-05", 3, kind: .usageBased))
        let finding = try #require(try await core.findings().first)
        let id = try await core.confirm(finding.id, as: UsageBasedServiceDetails(name: "Nimbus", category: .work)).id
        mail.clock.set("2027-01-06")

        try await mail.receive(
            .receipt("2027-01-05", 4, kind: .usageBased), .receipt("2027-01-05", 4, kind: .usageBased),
            .receipt("2026-11-05", 2, kind: .usageBased), .receipt("2027-01-05", nil, kind: .usageBased),
            .receipt("2027-01-09", 5, kind: .usageBased))

        let expected = [
            "2027-01-05 4 EUR confirmed", "2027-01-05 4 EUR confirmed", "2026-12-05 3 EUR confirmed",
            "2026-11-05 2 EUR confirmed",
        ]
        #expect(try await history(id) == expected)
        #expect(try await history(id) == expected)
        #expect(try await core.findings().isEmpty)
    }
}

/// Made-up Mailboxes that keep receiving emails, one for each item, and a clock.
struct FakeMail {
    let clock = FakeClock("2026-12-26")
    let storage = InMemoryStorage()
    private let count = Counter()

    var core: Subsflow { clock.core(storage) }

    /// Each item arrives in an email of its own, all found by one Scan.
    /// - Parameters:
    ///   - day: when the emails arrived, such as `2026-12-20`. Otherwise each did when the item says it was charged.
    ///   - timeZone: where the owner is.
    func receive(
        _ items: ReceiptItem..., in address: String = "owner@example.com", on day: String? = nil, hour: Int = 12,
        timeZone: String = "GMT"
    ) async throws {
        var answers: [String: ReadingResult] = [:]
        var messages: [FakeMailbox.Message] = []
        for item in items {
            let number = await count.next()
            answers["Receipt \(number)"] = .items([item])
            let received = day.map { CalendarDay.on($0).date.addingTimeInterval(Double(hour - 12) * 3600) } ?? item.date ?? now
            messages.append(
                message(UInt64(number), "Receipt \(number)", daysAgo: now.timeIntervalSince(received) / 86_400))
        }
        let core = Subsflow(
            reader: FakeReader(bySubject: answers), storage: storage, now: { now },
            timeZone: { TimeZone(identifier: timeZone)! })
        try await core.scan(
            FakeMailbox(messages, address: address), .between(DateInterval(start: daysAgo(3650), end: daysAgo(-3650))))
    }

    /// An email of that day that the reader can't read.
    func receiveUnreadable(_ day: String) async throws -> UnreadableReceipt {
        let number = await count.next()
        let core = Subsflow(
            reader: FakeReader(.couldNotRead(reason: "Unclear.")), storage: storage,
            now: { CalendarDay.on(day).date.addingTimeInterval(86_399) }, timeZone: { .gmt })
        let sent = message(
            UInt64(number), "Receipt \(number)",
            daysAgo: CalendarDay.on("2026-12-26").date.timeIntervalSince(CalendarDay.on(day).date) / 86_400)
        try await core.scan(FakeMailbox([sent]), .last(days: 2))
        return try #require(try await core.unreadableReceipts().first)
    }

    /// Such as `2026-12-05 9.99 EUR confirmed`, newest first.
    func history(_ id: UUID) async throws -> [String] {
        try await core.charges().of(id).map { "\($0.day) \($0.amount.amount) \($0.amount.currency) \($0.status)" }
    }

    private actor Counter {
        private var value = 0
        func next() -> Int { value += 1; return value }
    }
}

extension ReceiptItem {
    static func receipt(
        _ day: String, _ price: Decimal? = 9.99, every interval: RenewalInterval? = .init(1, .month),
        isTrial: Bool = false, kind: Kind = .subscription
    ) -> ReceiptItem {
        ReceiptItem(
            service: "Streamly", kind: kind, price: price.map { Money($0, "EUR") }, date: CalendarDay.on(day).date,
            renewal: interval, isTrial: isTrial)
    }
}

extension SubscriptionDetails {
    static func streamly(
        _ price: Decimal = 9.99, every interval: RenewalInterval = .init(1, .month), next: String = "2027-01-05"
    ) -> SubscriptionDetails {
        .sample("Streamly", price: Money(price, "EUR"), every: interval, next: next, category: .entertainment)
    }
}
