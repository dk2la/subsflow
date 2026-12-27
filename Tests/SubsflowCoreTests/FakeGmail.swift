import Foundation
import Synchronization
import SubsflowCore

/// Made-up Gmail accounts, reached with an app password.
final class FakeGmail: MailboxConnector {
    private struct Account {
        var password: String
        var messages: [FakeMailbox.Message]
        var problem: MailboxError?
    }

    static let refused = MailboxError.signInRefused("Google refused the app password.")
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
        guard let account = accounts.withLock({ $0[mailbox.address] }), account.password == secret.value else {
            return FakeMailbox([], address: mailbox.address, problem: Self.refused)
        }
        return FakeMailbox(account.messages, address: mailbox.address, problem: account.problem) { id in
            self.opened.withLock { $0.append(id) }
        }
    }
}

func makeCore(
    _ reader: FakeReader = FakeReader(.items([.streamly()])), gmail: FakeGmail,
    secrets: InMemorySecrets = InMemorySecrets(), storage: InMemoryStorage = InMemoryStorage(),
    now: @escaping @Sendable () -> Date = { SubsflowCoreTests.now }
) -> Subsflow {
    Subsflow(
        reader: reader, storage: storage, connector: gmail, secrets: secrets, now: now, timeZone: { .gmt })
}
