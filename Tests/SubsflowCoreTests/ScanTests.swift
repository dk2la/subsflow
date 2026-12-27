import Foundation
import SubsflowCore
import Testing

@Suite struct ScanTests {
    @Test func aReceiptBecomesAFindingWithItsDetails() async throws {
        let core = makeCore(FakeReader(.items([.streamly()])))

        try await core.scan(FakeMailbox([message(1)]), .last(days: 30))

        let finding = try #require(try await core.findings().first)
        #expect(try await core.findings().count == 1)
        #expect(finding.mailbox == "owner@example.com")
        #expect(finding.service == "Streamly")
        #expect(finding.kind == .subscription)
        #expect(finding.latest.item.price == Money(9.99, "EUR"))
        #expect(finding.latest.item.renewal == RenewalInterval(1, .month))
        #expect(finding.latest.item.isTrial == false)
        #expect(finding.latest.date == daysAgo(1))
        #expect(finding.latest.emailID == GmailMessageID(1))
    }

    // MARK: Duplicates

    @Test func severalReceiptsFromOneServiceAreOneFinding() async throws {
        let reader = FakeReader(bySubject: [
            "Receipt for November": .items([.streamly(price: 8.99)]),
            "Receipt for December": .items([
                ReceiptItem(service: "STREAMLY, Inc.", kind: .subscription, price: Money(9.99, "EUR"))
            ]),
        ])
        let core = makeCore(reader)

        try await core.scan(
            FakeMailbox([
                message(1, "Receipt for November", daysAgo: 31), message(2, "Receipt for December", daysAgo: 1),
            ]), .last(days: 60))

        let findings = try await core.findings()
        #expect(findings.count == 1)
        #expect(findings.first?.receipts.map(\.emailID) == [GmailMessageID(2), GmailMessageID(1)])
        #expect(findings.first?.latest.item.price == Money(9.99, "EUR"))
    }

    @Test func repeatedAndOverlappingScansCreateNoDuplicates() async throws {
        let reader = FakeReader(.items([.streamly()]))
        let core = makeCore(reader)
        let mailbox = FakeMailbox([message(1, daysAgo: 1), message(2, daysAgo: 20)])

        try await core.scan(mailbox, .last(days: 7))
        let first = try await core.findings()
        try await core.scan(mailbox, .last(days: 30))
        let again = try await core.scan(mailbox, .last(days: 30))

        let findings = try await core.findings()
        #expect(first.first?.receipts.count == 1)
        #expect(findings.count == 1)
        #expect(findings.first?.receipts.count == 2)
        #expect(findings.first?.id == first.first?.id)
        #expect(reader.seenIDs == [GmailMessageID(1), GmailMessageID(2)], "Each email is read once")
        #expect(again.alreadyScanned == 2)
    }

    @Test func aMailboxReachedThroughAnotherConnectionCreatesNoDuplicates() async throws {
        let core = makeCore(FakeReader(.items([.streamly()])))

        try await core.scan(FakeMailbox([message(1)], address: "owner@example.com"), .last(days: 30))
        try await core.scan(FakeMailbox([message(1)], address: " Owner@Example.com"), .last(days: 30))

        #expect(try await core.findings().map(\.receipts.count) == [1])
    }

    @Test func theSameServiceInTwoMailboxesIsTwoFindings() async throws {
        let core = makeCore(FakeReader(.items([.streamly()])))

        try await core.scan(FakeMailbox([message(1)], address: "home@example.com"), .last(days: 30))
        try await core.scan(FakeMailbox([message(1)], address: "work@example.com"), .last(days: 30))

        let findings = try await core.findings()
        #expect(findings.map(\.mailbox) == ["home@example.com", "work@example.com"])
        #expect(Set(findings.map(\.id)).count == 2)
    }

    @Test func anEmailOutsideTheRangeIsLeftAlone() async throws {
        let reader = FakeReader(.items([.streamly()]))
        let mailbox = FakeMailbox([message(1, daysAgo: 8), message(2, daysAgo: -1), message(3, daysAgo: 6)])

        try await makeCore(reader).scan(mailbox, .last(days: 7))

        #expect(mailbox.openedIDs == [GmailMessageID(3)])
        #expect(reader.seenIDs == [GmailMessageID(3)])
    }

    // MARK: What a Receipt shows

    @Test func oneTimePaymentsAreIgnored() async throws {
        let lamp = ReceiptItem(service: "Lamp Shop", kind: .oneTime, price: Money(40, "USD"))
        let core = makeCore(
            FakeReader(bySubject: ["Your lamp receipt": .items([lamp]), "Your store receipt": .items([lamp, .streamly()])]))

        let report = try await core.scan(
            FakeMailbox([message(1, "Your lamp receipt"), message(2, "Your store receipt")]), .last(days: 30))

        #expect(try await core.findings().map(\.service) == ["Streamly"])
        #expect(report.oneTimePayments == 2)
        #expect(report.receipts.map(\.item.service) == ["Streamly"])
    }

    @Test func subscriptionAndUsageFromOneServiceAreSeparate() async throws {
        let usage = ReceiptItem(service: "Streamly", kind: .usageBased, price: Money(3.2, "USD"))
        let core = makeCore(FakeReader(.items([.streamly(isTrial: true), usage])))

        try await core.scan(FakeMailbox([message(1)]), .last(days: 30))

        let findings = try await core.findings()
        #expect(findings.map(\.kind) == [.subscription, .usageBased])
        #expect(findings.map(\.latest.item.isTrial) == [true, false])
    }

    @Test func aReceiptThatCouldNotBeReadIsKeptForReview() async throws {
        let core = makeCore(
            FakeReader(.items([.streamly()]), bySubject: ["ใบเสร็จของคุณ": .couldNotRead(reason: "Thai isn't supported.")]))
        let mailbox = FakeMailbox([message(1, "ใบเสร็จของคุณ"), message(2)])

        let report = try await core.scan(mailbox, .last(days: 30))
        try await core.scan(mailbox, .last(days: 30))

        let unreadable = try await core.unreadableReceipts()
        #expect(unreadable.count == 1)
        #expect(unreadable.first?.emailID == GmailMessageID(1))
        #expect(unreadable.first?.subject == "ใบเสร็จของคุณ")
        #expect(unreadable.first?.reason == "Thai isn't supported.")
        #expect(report.unreadable == unreadable)
        #expect(try await core.findings().count == 1, "The other Receipt is still read")
    }

    @Test func aReceiptLinksToTheOriginalEmail() async throws {
        let core = makeCore(FakeReader(.items([.streamly()])))
        try await core.scan(FakeMailbox([message(0x18c_f00d)]), .last(days: 30))
        #expect(
            try await core.findings().first?.latest.link.absoluteString
                == "https://mail.google.com/mail/?authuser=owner@example.com#all/18cf00d")
    }

    // MARK: Failures

    @Test func aReaderThatIsNotReadyStopsTheScanBeforeTheMailboxIsTouched() async throws {
        let notReady = ReceiptReaderError.notReady("Turn on Apple Intelligence.")
        let mailbox = FakeMailbox([message(1)])
        await #expect(throws: notReady) {
            try await makeCore(FakeReader(notReady: notReady)).scan(mailbox, .last(days: 30))
        }
        #expect(mailbox.openedIDs.isEmpty)
    }

    @Test func anInterruptedScanCarriesOnWhereItStopped() async throws {
        let storage = InMemoryStorage()
        let mailbox = FakeMailbox([message(1, daysAgo: 1), message(2, daysAgo: 2)])
        await #expect(throws: ReceiptReaderError.self) {
            try await makeCore(FakeReader(.items([.streamly()]), failOnCall: 2), storage: storage)
                .scan(mailbox, .last(days: 30))
        }

        let reader = FakeReader(.items([.streamly()]))
        let core = makeCore(reader, storage: storage)
        try await core.scan(mailbox, .last(days: 30))

        #expect(reader.seenIDs == [GmailMessageID(2)])
        #expect(try await core.findings().map(\.receipts.count) == [2])
    }

    @Test func anEmailDeletedDuringTheScanIsSkipped() async throws {
        let core = makeCore(FakeReader(.items([.streamly()])))
        try await core.scan(FakeMailbox([message(1, text: nil), message(2)]), .last(days: 30))
        #expect(try await core.findings().map(\.receipts.count) == [1])
    }
}
