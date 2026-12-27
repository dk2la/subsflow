import Foundation
import SubsflowCore
import Testing

/// Merging two Subscriptions that are really the same one. Today is 26 December 2026.
@Suite struct MergeTests {
    private let mail = FakeMail()
    /// One and the same, because it remembers what can be undone.
    private let core: Subsflow
    private let work = "work@example.com"

    init() { core = mail.core }

    /// Tracks Streamly from a Receipt in one Mailbox.
    private func track(
        in address: String = "owner@example.com", from day: String = "2026-12-05", _ price: Decimal = 9.99,
        next: String = "2027-01-05"
    ) async throws -> UUID {
        try await mail.receive(.receipt(day, price), in: address)
        let finding = try #require(try await core.findings().first { $0.mailbox == address })
        return try await core.confirm(finding.id, as: .streamly(price, next: next)).id
    }

    @discardableResult
    private func merge(
        _ a: UUID, _ b: UUID, _ choose: (inout SubscriptionMerge) -> Void = { _ in }
    ) async throws -> UUID {
        var merge = try await core.merge(of: a, b)
        choose(&merge)
        return try await core.merge(merge).id
    }

    private func current(_ id: UUID) async throws -> SubsflowCore.Subscription {
        try #require(try await core.subscriptions()[id])
    }

    @Test func mergedSubscriptionsAreOneInTheListAndInTotals() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        #expect(try await core.subscriptions().totals.map(\.monthly) == [Money(19.98, "EUR")])

        let id = try await merge(a, b)

        #expect(try await core.subscriptions().matching().map(\.id) == [id])
        #expect(try await core.subscriptions().totals.map(\.monthly) == [Money(9.99, "EUR")])
        #expect(Set(try await current(id).sources.map(\.mailbox)) == ["owner@example.com", work])
        #expect(try await core.findings().isEmpty)
    }

    // MARK: Charges

    @Test func chargesFromBothSidesAreKeptAndOneSeenTwiceCountsOnce() async throws {
        let (a, b) = (try await track(), try await track(in: work, from: "2026-12-06"))
        try await mail.receive(.receipt("2026-11-05"), .receipt("2026-10-05"))
        try await mail.receive(.receipt("2026-11-05"), .receipt("2026-09-05"), in: work)

        #expect(try await core.merge(of: a, b).sharedCharges == 2)
        let id = try await merge(a, b)

        #expect(
            try await mail.history(id) == [
                "2026-12-05 9.99 EUR confirmed", "2026-11-05 9.99 EUR confirmed", "2026-10-05 9.99 EUR confirmed",
                "2026-09-05 9.99 EUR confirmed",
            ])
        #expect(try await core.charges().of(a).isEmpty)
    }

    @Test func anotherAmountOnTheSameDayIsAnotherCharge() async throws {
        let (a, b) = (try await track(), try await track(in: work, 12))
        #expect(try await core.merge(of: a, b).sharedCharges == 0)
        let id = try await merge(a, b)
        #expect(
            try await mail.history(id).sorted() == ["2026-12-05 12 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
    }

    /// Three days apart is still one Charge, four days are two.
    @Test(arguments: [("2026-12-08", 1), ("2026-12-09", 2)])
    func theSameAmountDaysApart(day: String, count: Int) async throws {
        let (a, b) = (try await track(), try await track(in: work, from: day))
        let id = try await merge(a, b)
        #expect(try await mail.history(id).count == count)
    }

    /// Each Charge is the same as at most one on the other side.
    @Test func twoChargesOnOneSideAreNotOneBecauseOfTheOther() async throws {
        let weekly = RenewalInterval(1, .week)
        try await mail.receive(.receipt("2026-12-06", every: weekly))
        try await mail.receive(.receipt("2026-12-05", every: weekly), .receipt("2026-12-07", every: weekly), in: work)
        var ids: [UUID] = []
        for finding in try await core.findings() {
            ids.append(try await core.confirm(finding.id, as: .streamly(every: weekly, next: "2026-12-28")).id)
        }
        let id = try await merge(ids[0], ids[1])
        #expect(try await mail.history(id).filter { $0.hasSuffix("confirmed") }.count == 2)
    }

    @Test func theOwnerCanSayThatBothWereReallyTaken() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        let id = try await merge(a, b) { $0.countsBoth = true }
        #expect(try await mail.history(id) == Array(repeating: "2026-12-05 9.99 EUR confirmed", count: 2))

        // It goes for later ones too.
        mail.clock.set("2027-01-06")
        try await mail.receive(.receipt("2027-01-05"))
        try await mail.receive(.receipt("2027-01-05"), in: work)
        #expect(try await mail.history(id).count == 4)
        #expect(try await current(id).details.renewal.next == .on("2027-02-05"))
    }

    @Test func chargesEnteredOrConfirmedByTheOwnerAreKept() async throws {
        let a = try await core.add(.streamly(next: "2026-12-26")).id
        let b = try await core.add(.streamly(12, next: "2026-12-27")).id
        mail.clock.set("2027-03-01")
        for charge in try await core.charges().of(a) where charge.day == .on("2027-01-26") {
            try await core.confirmCharge(charge.id)
        }
        for charge in try await core.charges().of(b) where charge.day == .on("2027-02-27") {
            try await core.confirmCharge(charge.id)
        }
        let id = try await merge(a, b)

        // Where nobody knows, one renewal is one Charge. What the owner confirmed stays.
        let history = try await mail.history(id)
        #expect(history.count == 3)
        #expect(history[0] == "2027-02-27 12 EUR confirmed")
        #expect(history[1] == "2027-01-26 9.99 EUR confirmed")
        #expect(history[2].hasSuffix("expected"))

        let expected = try #require(try await core.charges().of(id).last)
        try await core.confirmCharge(expected.id)
        #expect(try await core.charges().of(id).last?.status == .confirmed)
        try await core.undo()
        #expect(try await mail.history(id) == history)
    }

    @Test func aChargeTheOwnerConfirmedAndAReceiptOnTheOtherSideAreOne() async throws {
        let a = try await core.add(.streamly(next: "2026-12-26")).id
        mail.clock.set("2026-12-28")
        try await core.confirmCharge(try #require(try await core.charges().of(a).first).id)
        let b = try await track(in: work, from: "2026-12-27", next: "2027-01-27")
        let id = try await merge(a, b)
        #expect(try await mail.history(id) == ["2026-12-27 9.99 EUR confirmed"])
    }

    /// The two had their own intervals until then.
    @Test func theIntervalThatIsKeptDoesNotChangeOldCharges() async throws {
        let weekly = RenewalInterval(1, .week)
        try await mail.receive(
            .receipt("2026-12-05", 3, every: weekly), .receipt("2026-12-12", 3, every: weekly),
            .receipt("2026-12-19", 3, every: weekly))
        let finding = try #require(try await core.findings().first)
        let a = try await core.confirm(finding.id, as: .streamly(3, every: weekly, next: "2026-12-26")).id
        let b = try await track(in: work)
        let id = try await merge(a, b) { merge in
            for detail in SubscriptionMerge.Detail.allCases { merge[detail] = .second }
        }
        #expect(try await current(id).details.renewal.interval == RenewalInterval(1, .month))
        #expect(try await mail.history(id).count == 4)
    }

    @Test func aCorrectedPriceComesAlong() async throws {
        try await mail.receive(.receipt("2026-12-05", 999))
        let finding = try #require(try await core.findings().first)
        let a = try await core.confirm(finding.id, as: .streamly(9.99)).id
        let b = try await track(in: work)
        let id = try await merge(a, b)
        #expect(try await mail.history(id) == ["2026-12-05 9.99 EUR confirmed"])

        mail.clock.set("2027-01-06")
        try await mail.receive(.receipt("2027-01-05", 999))
        #expect(try await current(id).details.price == Money(9.99, "EUR"))
    }

    // MARK: Later Receipts

    @Test(arguments: ["owner@example.com", "work@example.com"])
    func aLaterReceiptFromEitherMailboxUpdatesIt(address: String) async throws {
        let (a, b) = (try await track(), try await track(in: work))
        let id = try await merge(a, b)
        mail.clock.set("2027-01-06")
        try await mail.receive(.receipt("2027-01-05", 12), in: address)

        let merged = try await current(id)
        #expect(merged.details.price == Money(12, "EUR"))
        #expect(merged.details.renewal.next == .on("2027-02-05"))
        #expect(try await mail.history(id).first == "2027-01-05 12 EUR confirmed")
        #expect(try await core.notices().map(\.subscriptionID) == [id])
        #expect(try await core.findings().isEmpty)
        #expect(try await core.subscriptions().count(in: nil) == 1)
    }

    @Test func aLaterChargeSeenInBothMailboxesCountsOnce() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        let id = try await merge(a, b)
        mail.clock.set("2027-01-08")
        try await mail.receive(.receipt("2027-01-05"))
        try await mail.receive(.receipt("2027-01-06"), in: work)
        #expect(try await mail.history(id) == ["2027-01-06 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        #expect(try await current(id).details.renewal.next == .on("2027-02-05"))
        #expect(try await core.notices().isEmpty)
    }

    /// One Mailbox may always show another amount, such as the price without tax.
    @Test func twoAmountsThatStayTheSameDoNotChangeThePrice() async throws {
        let (a, b) = (try await track(), try await track(in: work, 8))
        let id = try await merge(a, b) { $0[.price] = .first }
        for (today, day) in [("2027-01-06", "2027-01-05"), ("2027-02-06", "2027-02-05")] {
            mail.clock.set(today)
            try await mail.receive(.receipt(day))
            try await mail.receive(.receipt(day, 8), in: work)
        }
        #expect(try await current(id).details.price == Money(9.99, "EUR"))
        #expect(try await core.notices().isEmpty)
        #expect(try await mail.history(id).count == 6)
    }

    /// Merged between the Receipts of the two Mailboxes for one renewal.
    @Test func aReceiptJustAfterTheMergeIsForTheChargeJustBefore() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        mail.clock.set("2027-01-05")
        try await mail.receive(.receipt("2027-01-04"))
        let id = try await merge(a, b) { $0[.nextRenewal] = .second }
        #expect(try await current(id).details.renewal.next == .on("2027-01-05"))

        mail.clock.set("2027-01-07")
        #expect(try await mail.history(id) == ["2027-01-04 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        try await mail.receive(.receipt("2027-01-06"), in: work)
        #expect(try await mail.history(id) == ["2027-01-06 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
        #expect(try await current(id).details.renewal.next == .on("2027-02-05"))
    }

    @Test func aLateReceiptConfirmsAChargeExpectedBeforeTheMerge() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        mail.clock.set("2027-01-08")
        let id = try await merge(a, b)
        #expect(try await mail.history(id) == ["2027-01-05 9.99 EUR expected", "2026-12-05 9.99 EUR confirmed"])
        try await mail.receive(.receipt("2027-01-06"), in: work)
        #expect(try await mail.history(id) == ["2027-01-06 9.99 EUR confirmed", "2026-12-05 9.99 EUR confirmed"])
    }

    @Test func passedRenewalsAndEditsAfterTheMergeAddUp() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        let id = try await merge(a, b)
        mail.clock.set("2027-02-10")
        var details = try await current(id).details
        details.price = Money(20, "EUR")
        // Also through the id of one that was merged.
        try await core.edit(a, details)
        let history = [
            "2027-02-05 9.99 EUR expected", "2027-01-05 9.99 EUR expected", "2026-12-05 9.99 EUR confirmed",
        ]
        #expect(try await mail.history(id) == history)
        #expect(try await current(id).details == details)
        try await core.undo()
        #expect(try await mail.history(id) == history)
        #expect(try await current(id).details.price == Money(9.99, "EUR"))
    }

    /// As if they hadn't been merged. The owner kept a side's price, and didn't decide on an amount.
    @Test func aReceiptFromBeforeTheMergeThatIsFoundLaterStillCounts() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        mail.clock.set("2027-01-08")
        let id = try await merge(a, b) { merge in
            for detail in SubscriptionMerge.Detail.allCases { merge[detail] = .second }
        }
        try await mail.receive(.receipt("2027-01-07", 12), in: work)
        #expect(try await current(id).details.price == Money(12, "EUR"))
        #expect(try await current(id).details.renewal.next == .on("2027-02-05"))
        #expect(try await mail.history(id).first == "2027-01-07 12 EUR confirmed")
        #expect(try await core.notices().map(\.subscriptionID) == [id])
        try await core.markSeen(try #require(try await core.notices().first).id)

        mail.clock.set("2027-02-06")
        try await mail.receive(.receipt("2027-02-05", 12), in: work)
        #expect(try await current(id).details.price == Money(12, "EUR"))
        #expect(try await core.notices().isEmpty)
    }

    @Test func whatTheOwnerChangesAfterTheMergeWinsOverSuchAReceipt() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        mail.clock.set("2027-01-08")
        let id = try await merge(a, b)
        var details = try await current(id).details
        details.price = Money(7, "EUR")
        try await core.edit(id, details)
        try await mail.receive(.receipt("2027-01-07", 12))
        try await mail.receive(.receipt("2027-01-07", 12), in: work)
        #expect(try await current(id).details == details)

        try await core.undo()
        #expect(try await current(id).details.price == Money(12, "EUR"))
        try await core.changeState(of: id, to: .cancelled)
        #expect(try await current(id).state == .cancelled)
        mail.clock.set("2027-02-01")
        #expect(try await current(id).state == .cancelled)
        mail.clock.set("2027-02-06")
        #expect(try await current(id).state == .ended)
    }

    /// The owner hasn't seen the new price yet, on one that they cancelled.
    @Test func noticesTheOwnerHasNotSeenStay() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        try await core.changeState(of: b, to: .cancelled)
        mail.clock.set("2027-01-06")
        try await mail.receive(.receipt("2027-01-05", 12))
        try await mail.receive(.receipt("2027-01-05", 12), in: work)
        let before = Set(try await core.notices().map(\.id))
        #expect(before.count == 2)
        let id = try await merge(a, b)
        #expect(Set(try await core.notices().map(\.id)) == before)
        #expect(Set(try await core.notices().map(\.subscriptionID)) == [id])
    }

    // MARK: A Scan while the owner is choosing

    @Test func detailsThatChangedMeanwhileAreShownAgainFirst() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        mail.clock.set("2027-01-06")
        var merge = try await core.merge(of: a, b)
        merge[.price] = .second
        merge.countsBoth = true
        try await mail.receive(.receipt("2027-01-05", 12), in: work)

        await #expect(throws: SubscriptionMergeError.changed) { try await self.core.merge(merge) }
        #expect(try await core.subscriptions().count(in: nil) == 2)

        merge = try await core.updated(merge)
        #expect(merge[.price] == .second)
        #expect(merge.second.details.price == Money(12, "EUR"))
        #expect(merge.countsBoth)
        let merged = try await core.merge(merge)
        #expect(merged.details.price == Money(12, "EUR"))
        #expect(merged.details.renewal.next == .on("2027-02-05"))
    }

    @Test func aDayThatPassesMeanwhileIsNoticedToo() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        mail.clock.set("2027-01-05")
        let merge = try await core.merge(of: a, b)
        mail.clock.set("2027-01-06")
        await #expect(throws: SubscriptionMergeError.changed) { try await self.core.merge(merge) }
        #expect(try await core.updated(merge).first.details.renewal.next == .on("2027-02-05"))
    }

    // MARK: What to keep

    @Test func theOwnerChoosesWhatToKeep() async throws {
        let a = try await core.add(.sample("Streamly", price: Money(10, "EUR"), next: "2027-01-10")).id
        var other = SubscriptionDetails.sample(
            "Streamly Family", price: Money(90, "USD"), every: .init(1, .year), next: "2027-08-31",
            category: .entertainment)
        other.cancellationLink = .own(WebLink("https://streamly.example/cancel")!)
        let b = try await core.add(other, state: .trial).id
        try await core.setReminder(of: b, to: .daysBefore(3))

        let suggested = try await core.merge(of: a, b)
        #expect(SubscriptionMerge.Detail.allCases.filter { suggested[$0] == .second } == [.reminders, .cancellationLink])

        let id = try await merge(a, b) { merge in
            merge[.price] = .second
            merge[.nextRenewal] = .second
            merge[.category] = .second
        }
        let merged = try await current(id)
        #expect(
            merged.details == SubscriptionDetails(
                name: "Streamly", price: Money(90, "USD"),
                renewal: RenewalSchedule(every: .init(1, .month), next: .on("2027-08-31")), category: .entertainment,
                cancellationLink: other.cancellationLink))
        #expect(merged.state == .active)
        #expect(merged.reminders == ReminderChoices(trialDays: 3))
    }

    @Test func theOneStillInUseIsSuggestedAndElseTheOneChargedLast() async throws {
        let (a, b) = (try await track(), try await track(in: work, from: "2026-12-20", 12, next: "2027-01-20"))
        #expect(try await core.merge(of: a, b)[.price] == .second)
        #expect(try await core.merge(of: b, a)[.price] == .first)
        try await core.changeState(of: b, to: .cancelled)
        #expect(try await core.merge(of: a, b)[.price] == .first)
        #expect(try await core.merge(of: a, b)[.state] == .first)
    }

    @Test func aDateInThePastIsOnlyForOneThatHasEnded() async throws {
        let a = try await core.add(.streamly(next: "2026-12-28")).id
        try await core.changeState(of: a, to: .cancelled)
        let b = try await core.add(.streamly(next: "2027-06-01")).id
        mail.clock.set("2027-03-01")
        var merge = try await core.merge(of: a, b)
        #expect(merge.first.state == .ended)
        #expect(!merge.offers(.first, for: .nextRenewal))
        merge[.nextRenewal] = .first
        #expect(merge[.nextRenewal] == .second)

        merge[.state] = .first
        merge[.nextRenewal] = .first
        #expect(merge[.nextRenewal] == .first)
        merge[.state] = .second
        #expect(merge[.nextRenewal] == .second)
        #expect(try await core.merge(merge).state == .active)
    }

    /// The link is known by the service's name, and the other name isn't known.
    @Test func aKnownCancellationLinkSurvivesAnotherName() async throws {
        let a = try await core.add(.sample("Netflix", next: "2027-01-10")).id
        let b = try await core.add(.sample("Films", next: "2027-01-10")).id
        let page = try #require(try await current(a).details.cancellationPage)
        let id = try await merge(a, b) { $0[.name] = .second }
        #expect(try await current(id).details.name == "Films")
        #expect(try await current(id).details.cancellationPage == page)
    }

    // MARK: Undo and links

    @Test func undoBringsBothBackExactly() async throws {
        let a = try await track()
        let b = try await core.add(.sample("Streamly", next: "2026-12-26")).id
        mail.clock.set("2027-02-10")
        try await core.setReminder(of: b, to: .daysBefore(5))
        for charge in try await core.charges().of(b).prefix(1) { try await core.confirmCharge(charge.id) }
        let before = try await core.subscriptions().matching()
        let charges = (try await core.charges().of(a), try await core.charges().of(b))

        let id = try await merge(a, b)
        #expect(try await core.undoable == UndoableChange(.merged, [id]))
        // Found in between.
        try await mail.receive(.receipt("2027-02-05"))
        #expect(try await mail.history(id).contains("2027-02-05 9.99 EUR confirmed"))
        try await core.undo()

        #expect(try await core.subscriptions().matching() == before)
        #expect(try await core.charges().of(b) == charges.1)
        #expect(try await core.charges().of(a).count == charges.0.count)
        #expect(try await mail.history(a).first == "2027-02-05 9.99 EUR confirmed")
        #expect(try await core.charges().of(id).isEmpty)
        try await merge(a, b)
        #expect(try await core.subscriptions().count(in: nil) == 1)
    }

    @Test func linksToEitherOneOpenTheMergedOne() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        let id = try await merge(a, b)
        for old in [a, b] {
            let link = try #require(SubscriptionLink(SubscriptionLink(to: old).url))
            #expect(try await core.subscriptions()[link.id]?.id == id)
        }
        await #expect(throws: SubscriptionError.notFound) { try await self.core.merge(of: a, b) }
    }

    @Test func aMergedOneCanBeMergedAgain() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        let c = try await track(in: "home@example.com", from: "2026-11-05")
        let both = try await merge(a, b) { $0.countsBoth = true }
        let id = try await merge(both, c)
        #expect(try await mail.history(id).count == 3)
        #expect(try await core.subscriptions()[a]?.id == id)

        mail.clock.set("2027-01-06")
        for address in ["owner@example.com", work, "home@example.com"] {
            try await mail.receive(.receipt("2027-01-05"), in: address)
        }
        // The first two are still apart. The third one is the same as one of them.
        #expect(try await mail.history(id).count == 5)

        try await core.undo()
        #expect(Set(try await core.subscriptions().matching().map(\.id)) == [both, c])
    }

    @Test func remindersAndTheExportShowItOnce() async throws {
        let (a, b) = (try await track(), try await track(in: work))
        let id = try await merge(a, b)
        try await core.setReminder(of: id, to: .daysBefore(1))
        #expect(Set(try await core.reminders().map(\.subscription.id)) == [id])
        let items = String(decoding: try await core.export(.items), as: UTF8.self)
        #expect(items.split(separator: "\r\n").count == 2)
        #expect(items.contains(work))
        let charges = String(decoding: try await core.export(.charges), as: UTF8.self)
        #expect(charges.split(separator: "\r\n").count == 2)
    }
}
