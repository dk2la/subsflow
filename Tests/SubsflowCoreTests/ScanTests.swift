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
}
