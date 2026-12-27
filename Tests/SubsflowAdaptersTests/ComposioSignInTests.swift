import Foundation
import SubsflowCore
import Synchronization
import Testing

@testable import SubsflowAdapters

@Suite struct ComposioSignInTests {
    /// Signs in and returns the Mailbox and the links that were opened.
    private func signIn(_ composio: FakeComposio) async throws -> (ComposioMailbox, [String]) {
        let opened = Mutex<[String]>([])
        let mailbox = try await ComposioSignIn(client: composio.client()).mailbox(for: "owner@example.com") { link in
            opened.withLock { $0.append(link.absoluteString) }
        }
        return (mailbox, opened.withLock { $0 })
    }

    private func newProject(_ statuses: [String], address: String = "owner@example.com") -> FakeComposio {
        FakeComposio {
            $0.addresses = [:]
            $0.statuses = [:]
            $0.nextAccount = ("ca_new", address, statuses)
        }
    }

    private func body(_ composio: FakeComposio, of name: String) throws -> NSDictionary {
        let data = try #require(composio.requests.first { $0.name == name }?.body)
        return try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    @Test func theFirstSignInOpensGoogleAndWaits() async throws {
        let composio = newProject(["INITIATED", "INACTIVE", "ACTIVE"])

        let (mailbox, opened) = try await signIn(composio)

        #expect(opened == ["https://connect.composio.dev/link/lk_1"])
        #expect(mailbox.accountID == "ca_new")
        #expect(mailbox.address == "owner@example.com")
        #expect(
            try body(composio, of: "POST auth_configs") == [
                "toolkit": ["slug": "gmail"],
                "auth_config": ["type": "use_composio_managed_auth", "name": "Subsflow Gmail"],
            ])
        #expect(
            try body(composio, of: "POST connected_accounts/link") == ["auth_config_id": "ac_new", "user_id": "subsflow"])
    }

    @Test func aMailboxAlreadyConnectedIsUsedAgain() async throws {
        let composio = FakeComposio {
            $0.addresses = ["ca_1": "work@example.com", "ca_2": "owner@example.com"]
            $0.statuses = ["ca_1": "ACTIVE", "ca_2": "ACTIVE"]
        }
        let (mailbox, opened) = try await signIn(composio)
        #expect(mailbox.accountID == "ca_2")
        #expect(opened.isEmpty)
        #expect(composio.requests.allSatisfy { !$0.name.hasPrefix("DELETE") })
    }

    @Test func anEndedConnectionLeadsToANewSignIn() async throws {
        let composio = FakeComposio {
            $0.authConfigs = [("ac_other", "Something else"), ("ac_ours", "Subsflow Gmail")]
            $0.exceptions = [.init(request: "Gmail profile", status: 200, body: #"{"status":401,"data":null}"#)]
            $0.nextAccount = ("ca_new", "owner@example.com", ["ACTIVE"])
        }
        #expect(try await signIn(composio).0.accountID == "ca_new")
        #expect(try body(composio, of: "POST connected_accounts/link")["auth_config_id"] as? String == "ac_ours")
        #expect(!composio.requests.contains { $0.name == "POST auth_configs" })
    }

    @Test func signingInToAnotherAddressIsRefusedAndNotKept() async throws {
        let composio = newProject(["ACTIVE"], address: "someone.else@example.com")
        let error = await #expect(throws: MailboxError.self) { try await signIn(composio) }
        let message = error?.localizedDescription ?? ""
        #expect(message.contains("someone.else@example.com") && message.contains("owner@example.com"))
        #expect(composio.requests.last?.name == "DELETE connected_accounts/ca_new")
    }

    @Test func aConnectionThatCannotBeRemovedIsMentioned() async throws {
        let composio = newProject(["ACTIVE"], address: "someone.else@example.com")
        composio.state.withLock {
            $0.exceptions = [.init(request: "DELETE connected_accounts/ca_new", status: 400)]
        }
        let error = await #expect(throws: MailboxError.self) { try await signIn(composio) }
        #expect(error?.localizedDescription.contains("https://dashboard.composio.dev") == true)
    }

    @Test(arguments: [["INITIATED", "FAILED"], ["EXPIRED"], Array(repeating: "INITIATED", count: 1000)])
    func aSignInThatIsNotFinishedEndsWithAClearMessage(statuses: [String]) async throws {
        let composio = newProject(statuses)
        let error = await #expect(throws: MailboxError.self) { try await signIn(composio) }
        guard case .signInRefused(let message) = error else {
            Issue.record("Got \(String(describing: error))")
            return
        }
        #expect(message.contains("again"))
        // The link itself stops working after 10 minutes.
        #expect(composio.pauses.reduce(.zero, +) <= .seconds(600))
    }

    @Test func aLinkThatIsNotSecureIsNotOpened() async throws {
        let composio = newProject(["ACTIVE"])
        composio.state.withLock {
            $0.exceptions = [
                .init(
                    request: "POST connected_accounts/link", status: 201,
                    body: #"{"redirect_url":"file:///etc/hosts","connected_account_id":"ca_new"}"#)
            ]
        }
        let error = await #expect(throws: MailboxError.self) { try await signIn(composio) }
        guard case .unexpectedResponse = error else {
            Issue.record("Got \(String(describing: error))")
            return
        }
    }

    // MARK: Waiting for the owner

    /// The iPhone app is suspended while the owner is in the browser, which can end a request in any of these ways.
    @Test func losingTheConnectionWhileWaitingDoesNotEndTheSignIn() async throws {
        let composio = newProject(["INITIATED", "ACTIVE"])
        composio.state.withLock {
            $0.exceptions = [.networkConnectionLost, .notConnectedToInternet, .timedOut, .cannotFindHost].map {
                .init(request: "GET connected_accounts/ca_new", error: $0)
            }
        }
        #expect(try await signIn(composio).0.accountID == "ca_new")
    }

    @Test func stayingOfflineEndsTheWait() async throws {
        let composio = newProject(["INITIATED"])
        composio.state.withLock {
            $0.exceptions = Array(
                repeating: .init(request: "GET connected_accounts/ca_new", error: .notConnectedToInternet), count: 1000)
        }
        let error = await #expect(throws: MailboxError.self) { try await signIn(composio) }
        guard case .unreachable = error else { return #expect(Bool(false), "Got \(String(describing: error))") }
    }

    /// Otherwise the owner could still finish in the browser, and Composio would hold access nobody knows about.
    @Test func aSignInTheOwnerGivesUpIsTakenBack() async throws {
        let composio = newProject(Array(repeating: "INITIATED", count: 1000))
        let client = composio.client(pause: { _ in throw CancellationError() })
        await #expect(throws: CancellationError.self) {
            try await ComposioSignIn(client: client).mailbox(for: "owner@example.com") { _ in }
        }
        #expect(composio.requests.last?.name == "DELETE connected_accounts/ca_new")
        #expect(composio.requests.last?.query == [:], "Revoking could end another Mailbox's connection")
    }

    @Test(.timeLimit(.minutes(1))) func takingBackWorksInACancelledTask() async throws {
        let composio = newProject(Array(repeating: "INITIATED", count: 1000))
        let client = ComposioClient(
            key: ComposioKey("ak_secret"),
            send: { request in
                try Task.checkCancellation()
                return try composio.answer(request)
            }, pause: { _ in try await Task.sleep(for: .milliseconds(1)) })
        let (opened, open) = AsyncStream.makeStream(of: Void.self)
        let task = Task {
            try await ComposioSignIn(client: client).mailbox(for: "owner@example.com") { _ in open.yield() }
        }
        for await _ in opened { break }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(composio.requests.last?.name == "DELETE connected_accounts/ca_new")
    }

    @Test func aBrowserThatDoesNotOpenIsAnErrorAndLeavesNothing() async throws {
        struct NoBrowser: Error {}
        let composio = newProject(["INITIATED"])
        await #expect(throws: NoBrowser.self) {
            try await ComposioSignIn(client: composio.client()).mailbox(for: "owner@example.com") { _ in
                throw NoBrowser()
            }
        }
        #expect(composio.requests.last?.name == "DELETE connected_accounts/ca_new")
    }
}
