import Foundation
import SubsflowCore

/// Connects Mailboxes through Composio, with the owner's API key and Google's own sign-in page.
///
/// Composio's servers hold the access that Google gives, and by default it is full access to the Mailbox.
/// Subsflow only ever uses it to read.
public struct ComposioSignIn: Sendable {
    private static let pollInterval = Duration.seconds(2)
    /// Composio's sign-in link works for 10 minutes.
    private static let polls = 300

    private let client: ComposioClient

    public init(key: ComposioKey) { self.init(client: ComposioClient(key: key)) }

    init(client: ComposioClient) { self.client = client }

    /// The Mailbox with this address, ready to Scan. If Composio isn't connected to it yet, opens Google's
    /// sign-in and waits until the owner finishes, or for 10 minutes at most.
    ///
    /// - Parameter openSignIn: shows the page to the owner in a browser and returns without waiting for them.
    /// - Throws: `MailboxError.signInRefused` if the owner signs in to a different address.
    public func mailbox(for address: String, openSignIn: @Sendable (URL) async throws -> Void) async throws
        -> ComposioMailbox
    {
        for account in try await client.activeAccounts() {
            let mailbox = ComposioMailbox(address: address, accountID: account, client: client)
            if try await mailbox.owner() == .matches { return mailbox }
        }

        let (link, account) = try await client.signInLink(authConfig: client.authConfig())
        try await openSignIn(link)
        try await waitForSignIn(account)

        let mailbox = ComposioMailbox(address: address, accountID: account, client: client)
        switch try await mailbox.owner() {
        case .matches: return mailbox
        case .differs(let other):
            throw await discard(account, ComposioMailbox.wrongAddress(other, expected: address))
        case .refused: throw await discard(account, ComposioMailbox.refused)
        }
    }

    private func waitForSignIn(_ account: String) async throws {
        for _ in 0..<Self.polls {
            switch try await client.status(of: account) {
            case .active: return
            case .waiting: try await client.pause(Self.pollInterval)
            case .ended:
                throw MailboxError.signInRefused("The Google sign-in was cancelled or refused. Try signing in again.")
            }
        }
        throw MailboxError.signInRefused("The Google sign-in wasn't finished in time. Try signing in again.")
    }

    /// Removes a connection that was just made but can't be used, so that Composio doesn't keep access to a
    /// Mailbox the owner didn't mean to connect.
    private func discard(_ account: String, _ reason: MailboxError) async -> MailboxError {
        do {
            try await client.delete(account: account)
            return reason
        } catch {
            return .signInRefused(
                "\(reason.localizedDescription) Composio still holds the unused connection: remove it at https://dashboard.composio.dev"
            )
        }
    }
}
