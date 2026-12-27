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
    /// How long to wait after each failure in a row before giving up. On the iPhone, the app is suspended while the owner
    /// is in the browser, and its network may take a moment to come back.
    private static let pausesWhileOffline: [Duration] = [2, 4, 8, 16, 32].map { .seconds($0) }

    private let client: ComposioClient

    public init(key: ComposioKey) { self.init(client: ComposioClient(key: key)) }

    init(client: ComposioClient) { self.client = client }

    /// The Mailbox with this address, ready to Scan. If Composio isn't connected to it yet, opens Google's
    /// sign-in and waits until the owner finishes, or for 10 minutes at most.
    ///
    /// Cancel the task to stop waiting. However it ends without a Mailbox, Composio is told to delete the connection, so
    /// that finishing in the browser later gives it no access.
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
        do {
            try await openSignIn(link)
            try await waitForSignIn(account)

            let mailbox = ComposioMailbox(address: address, accountID: account, client: client)
            switch try await mailbox.owner() {
            case .matches: return mailbox
            case .differs(let other): throw ComposioMailbox.wrongAddress(other, expected: address)
            case .refused: throw ComposioMailbox.refused
            }
        } catch {
            throw await discard(account, error)
        }
    }

    private func waitForSignIn(_ account: String) async throws {
        var failures = 0
        for _ in 0..<Self.polls {
            do {
                switch try await client.status(of: account) {
                case .active: return
                case .waiting: try await client.pause(Self.pollInterval)
                case .ended:
                    throw MailboxError.signInRefused(
                        "The Google sign-in was cancelled or refused. Try signing in again.")
                }
                failures = 0
            } catch MailboxError.unreachable(let reason) {
                guard failures < Self.pausesWhileOffline.count else { throw MailboxError.unreachable(reason) }
                try await client.pause(Self.pausesWhileOffline[failures])
                failures += 1
            }
        }
        throw MailboxError.signInRefused("The Google sign-in wasn't finished in time. Try signing in again.")
    }

    /// Removes a connection that was just made but isn't used, so that Composio doesn't keep access that the owner didn't
    /// mean to give. Doesn't revoke it: the Google account may be that of another connected Mailbox.
    private func discard(_ account: String, _ reason: any Error) async -> any Error {
        let client = client
        do {
            // Also when the owner stopped waiting, which cancels everything in this task.
            try await Task { try await client.delete(account: account, revoking: false) }.value
            return reason
        } catch {
            let reason = reason is CancellationError ? "You stopped the sign-in." : reason.localizedDescription
            return MailboxError.signInRefused(
                "\(reason) Composio may still hold the unused connection: remove it at https://dashboard.composio.dev")
        }
    }
}
