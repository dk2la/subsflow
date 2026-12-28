import Foundation
import SubsflowCore
import Testing

@testable import SubsflowAdapters

@Suite struct ReaderTests {
    private let received = try! Date("2026-12-20T08:00:00Z", strategy: .iso8601)

    private func result(_ json: String) throws -> ReadingResult {
        try JSONDecoder().decode(ExtractedReceipt.self, from: Data(json.utf8)).result(receivedOn: received)
    }

    @Test func everyDetailIsKept() throws {
        let result = try result(
            #"{"isReceipt":true,"items":[{"service":" Streamly ","payment":"subscription","amount":9.99,"currency":"eur","date":"2026-12-19","renewalUnit":"month","renewalCount":3,"isTrial":true}]}"#)
        #expect(
            result
                == .items([
                    ReceiptItem(
                        service: "Streamly", kind: .subscription, price: Money(Decimal(string: "9.99")!, "EUR"),
                        date: try Date("2026-12-19T12:00:00Z", strategy: .iso8601), renewal: RenewalInterval(3, .month),
                        isTrial: true)
                ]))
    }

    @Test func missingAndImplausibleDetailsAreLeftOut() throws {
        let result = try result(
            #"""
            {"isReceipt":true,"items":[
              {"service":"Cloudy","payment":"usageBased","isTrial":true},
              {"service":"Lamp","payment":"oneTime","amount":5,"currency":"$","date":"2019-01-01","renewalUnit":"year","isTrial":false},
              {"service":"Streamly","payment":"subscription","amount":-1,"currency":"EUR","renewalUnit":"year","isTrial":false},
              {"service":"Newsly","payment":"subscription","amount":5,"currency":"credits","date":"soon","renewalCount":0,"renewalUnit":"week","isTrial":false}
            ]}
            """#)
        #expect(
            result
                == .items([
                    ReceiptItem(service: "Cloudy", kind: .usageBased),
                    ReceiptItem(service: "Lamp", kind: .oneTime, price: Money(5, "USD")),
                    ReceiptItem(service: "Streamly", kind: .subscription, renewal: RenewalInterval(1, .year)),
                    ReceiptItem(service: "Newsly", kind: .subscription, renewal: RenewalInterval(1, .week)),
                ]))
    }

    @Test func notAReceiptIsEmpty() throws {
        #expect(try result(#"{"isReceipt":false,"items":[]}"#) == .items([]))
    }

    @Test func aReceiptWithoutAServiceCouldNotBeRead() throws {
        for items in ["", #"{"service":" ","payment":"subscription","isTrial":false}"#] {
            guard case .couldNotRead = try result(#"{"isReceipt":true,"items":[\#(items)]}"#) else {
                Issue.record("Expected it to need review")
                return
            }
        }
    }

    /// These need no model: such emails never reach it.
    @Test(arguments: [
        "Спасибо за оплату подписки. Сумма списания составила 299 рублей. Streamly Premium",
        "ขอบคุณสำหรับการชำระเงิน ยอดรวมทั้งหมด 259 บาทต่อเดือน Streamly",
        "",
    ])
    func whatTheOnDeviceModelCannotReadGoesToReview(text: String) async throws {
        let header = EmailHeader(id: GmailMessageID(1), sender: "Streamly", subject: "", date: received)
        guard case .couldNotRead = try await OnDeviceReceiptReader().read(Email(header: header, text: text)) else {
            Issue.record("Expected it to need review")
            return
        }
    }
}
