import Foundation
import SubsflowCore
import Testing

/// Links that open a Subscription from outside the app.
@Suite struct SubscriptionLinkTests {
    private let id = UUID(uuidString: "0F8FAD5B-D9CB-469F-A165-70867728950E")!

    @Test func aLinkLeadsToItsSubscription() throws {
        #expect(SubscriptionLink(SubscriptionLink(to: id).url)?.id == id)
        let written = try #require(URL(string: "subsflow://subscription/0f8fad5b-d9cb-469f-a165-70867728950e"))
        #expect(SubscriptionLink(written)?.id == id)
    }

    @Test(arguments: [
        "https://subscription/0F8FAD5B-D9CB-469F-A165-70867728950E", "subsflow://subscription", "subsflow://settings",
        "subsflow://subscription/rent", "subsflow://subscription/0F8FAD5B-D9CB-469F-A165-70867728950E/edit",
    ])
    func anythingElseLeadsNowhere(url: String) throws {
        #expect(SubscriptionLink(try #require(URL(string: url))) == nil)
    }
}
