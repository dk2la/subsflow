import Foundation
import SubsflowCore
import Testing

/// Where the owner cancels a Subscription with its provider.
@Suite struct CancellationLinkTests {
    private let core = FakeClock("2027-01-10").core()

    private func page(of details: SubscriptionDetails) async throws -> String? {
        let id = try await core.add(details).id
        return try await core.subscriptions()[id]?.details.cancellationPage?.text
    }

    @Test(arguments: ["Netflix", "netflix", "Netflix, Inc.", "Netflix.com"])
    func aWellKnownServiceHasALinkFromTheStart(name: String) async throws {
        #expect(try await page(of: .sample(name)) == "https://www.netflix.com/cancelplan")
    }

    /// A wrong link is worse than none, so a similar name isn't enough.
    @Test(arguments: ["Streamly", "Netflix Fan Club", "Not Netflix"])
    func anotherServiceHasNone(name: String) async throws {
        #expect(try await page(of: .sample(name)) == nil)
    }

    @Test func theOwnersLinkReplacesTheKnownOne() async throws {
        var details = SubscriptionDetails.sample("Netflix")
        details.cancellationLink = try #require(CancellationLink(typed: "streamly.example/cancel", for: "Netflix"))
        #expect(try await page(of: details) == "https://streamly.example/cancel")
    }

    @Test func theOwnerCanRemoveAKnownLink() async throws {
        var details = SubscriptionDetails.sample("Netflix")
        details.cancellationLink = try #require(CancellationLink(typed: " ", for: "Netflix"))
        #expect(try await page(of: details) == nil)
    }

    /// Otherwise it wouldn't follow a later correction of the known link.
    @Test func leavingTheKnownLinkAsItIsDoesNotMakeItTheOwners() {
        #expect(CancellationLink(typed: "https://www.netflix.com/cancelplan", for: "Netflix") == .known)
        #expect(CancellationLink(typed: "", for: "Streamly") == .known)
    }

    @Test(arguments: [
        ("https://streamly.example/a?b=c#d", "https://streamly.example/a?b=c#d"),
        ("HTTP://streamly.example", "HTTP://streamly.example"),
        (" streamly.example ", "https://streamly.example"),
        ("streamly.example:8080/x", "https://streamly.example:8080/x"),
    ])
    func aWebAddressIsAccepted(typed: String, link: String) {
        #expect(WebLink(typed)?.text == link)
    }

    @Test(arguments: [
        "", "cancel", "javascript:alert(1)", "file:///etc/hosts", "mailto:help@streamly.example", "tel:123",
        "ftp://streamly.example", "https://", "https://.", "two words.example", "https://owner:secret@streamly.example",
        "https://www.netflix.com@streamly.example",
    ])
    func anythingElseIsRefused(typed: String) {
        #expect(WebLink(typed) == nil)
    }

    @Test func aLinkThatIsNotAWebAddressCannotBeChosen() {
        #expect(CancellationLink(typed: "javascript:alert(1)", for: "Netflix") == nil)
    }
}
