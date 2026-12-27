import Foundation
import SubsflowCore

/// Opens each Mailbox through the connection the owner chose for it.
public struct GmailConnector: MailboxConnector {
    private let composio: @Sendable (ComposioKey) -> ComposioClient

    public init() { self.init { ComposioClient(key: $0) } }

    init(composio: @escaping @Sendable (ComposioKey) -> ComposioClient) { self.composio = composio }

    public func open(_ mailbox: ConnectedMailbox, secret: Secret) -> any Mailbox {
        switch mailbox.connection {
        case .appPassword: IMAPMailbox(address: mailbox.address, password: AppPassword(secret.value))
        case .composio(let account):
            ComposioMailbox(address: mailbox.address, accountID: account, client: client(secret))
        }
    }

    public func checkComposioKey(_ key: Secret) async throws { _ = try await client(key).activeAccounts() }

    public func signInThroughComposio(
        to address: String, key: Secret, openSignIn: @Sendable (URL) async throws -> Void
    ) async throws -> String {
        try await ComposioSignIn(client: client(key)).mailbox(for: address, openSignIn: openSignIn).accountID
    }

    public func removeFromComposio(_ account: String, key: Secret, revoking: Bool) async throws {
        try await client(key).delete(account: account, revoking: revoking)
    }

    private func client(_ key: Secret) -> ComposioClient { composio(ComposioKey(key.value)) }
}
