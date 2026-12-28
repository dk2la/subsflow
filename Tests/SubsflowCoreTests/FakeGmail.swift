import Foundation
import Synchronization
import SubsflowCore

/// Made-up Gmail accounts, reached with an app password or through made-up Composio projects.
final class FakeGmail: MailboxConnector {
    private struct Account {
        var password: String
        var messages: [FakeMailbox.Message]
        var problem: MailboxError?
    }

    struct Removal: Equatable {
        var account: String
        var isRevoked: Bool
    }

    struct Composio {
        /// The connections each project holds: the address of each account, by API key.
        var projects: [String: [String: String]] = ["ak_made_up": [:]]
        /// Thrown by the next sign-ins, once the page is open.
        var signInProblem: (any Error & Sendable)?
        /// Runs while the owner is signing in.
        var whileSigningIn: (@Sendable () async throws -> Void)?
        var removalProblem: MailboxError?
        var removed: [Removal] = []
        var signIns = 0
    }

    static let refused = MailboxError.signInRefused("Google refused the app password.")
    static let composioRefused = MailboxError.signInRefused("Composio refused.")
    let composio = Mutex(Composio())
    private let accounts = Mutex<[String: Account]>([:])
    private let opened = Mutex<[GmailMessageID]>([])

    /// The emails whose text was downloaded, from any account.
    var openedIDs: [GmailMessageID] { opened.withLock { $0 } }
    func forgetOpened() { opened.withLock { $0 = [] } }

    init(_ accounts: [String: [FakeMailbox.Message]] = ["owner@example.com": []], password: String = "abcd efgh") {
        for (address, messages) in accounts { set(address, password: password, messages) }
    }

    func set(_ address: String, password: String = "abcd efgh", _ messages: [FakeMailbox.Message]) {
        accounts.withLock { $0[address] = Account(password: password, messages: messages) }
    }

    func breakConnection(to address: String, _ problem: MailboxError = refused) {
        accounts.withLock { $0[address]?.problem = problem }
    }

    func open(_ mailbox: ConnectedMailbox, secret: Secret) async throws -> any Mailbox {
        let account = accounts.withLock { $0[mailbox.address] }
        switch mailbox.connection {
        case .appPassword:
            guard let account, account.password == secret.value else {
                return FakeMailbox([], address: mailbox.address, problem: Self.refused)
            }
            return FakeMailbox(account.messages, address: mailbox.address, problem: account.problem) { id in
                self.opened.withLock { $0.append(id) }
            }
        case .composio(let id):
            guard let account, composio.withLock({ $0.projects[secret.value]?[id] }) == mailbox.address else {
                return FakeMailbox([], address: mailbox.address, problem: Self.composioRefused)
            }
            return FakeMailbox(account.messages, address: mailbox.address, problem: account.problem) { id in
                self.opened.withLock { $0.append(id) }
            }
        }
    }

    func checkComposioKey(_ key: Secret) async throws {
        guard composio.withLock({ $0.projects[key.value] }) != nil else { throw Self.composioRefused }
    }

    func signInThroughComposio(
        to address: String, key: Secret, openSignIn: @Sendable (URL) async throws -> Void
    ) async throws -> String {
        try await checkComposioKey(key)
        let existing = composio.withLock { $0.projects[key.value]!.first { $0.value == address }?.key }
        if let existing { return existing }
        try await openSignIn(URL(string: "https://composio.example/sign-in")!)
        let (work, problem) = composio.withLock { ($0.whileSigningIn, $0.signInProblem) }
        try await work?()
        if let problem { throw problem }
        return composio.withLock {
            $0.signIns += 1
            let id = "ca_\($0.signIns)"
            $0.projects[key.value]![id] = address
            return id
        }
    }

    func removeFromComposio(_ account: String, key: Secret, revoking: Bool) async throws {
        try composio.withLock {
            if let problem = $0.removalProblem { throw problem }
            guard $0.projects[key.value]?[account] != nil else { throw Self.composioRefused }
            $0.projects[key.value]![account] = nil
            $0.removed.append(Removal(account: account, isRevoked: revoking))
        }
    }
}

func makeCore(
    _ reader: FakeReader = FakeReader(.items([.streamly()])), gmail: FakeGmail,
    secrets: any SecretStorage = InMemorySecrets(), storage: any Storage = InMemoryStorage(),
    now: @escaping @Sendable () -> Date = { SubsflowCoreTests.now }
) -> Subsflow {
    Subsflow(
        reader: reader, storage: storage, connector: gmail, secrets: secrets, now: now, timeZone: { .gmt })
}
