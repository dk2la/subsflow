import Foundation

extension Subsflow {
    /// Connects a Mailbox through Composio, once the owner has signed in with Google. A Mailbox that is already
    /// connected switches to it, or gets a working connection again, and keeps everything else. If this throws, nothing
    /// has changed. Cancel the task to stop waiting for the owner.
    ///
    /// - Parameters:
    ///   - key: a Composio API key to keep from now on. Nil to use the one there is.
    ///   - openSignIn: shows Google's sign-in to the owner in a browser and returns without waiting for them. It isn't
    ///     called if Composio is connected to the Mailbox already.
    @discardableResult
    public func connectThroughComposio(
        _ address: String, key: Secret? = nil, openSignIn: @Sendable (URL) async throws -> Void
    ) async throws -> MailboxChange {
        let address = try await listedAddress(for: address)
        let stored = try await secrets.secret(.composioKey)
        let entered = key.map(\.trimmed)
        guard let key = entered ?? stored else { throw MailboxError.signInRefused("Enter your Composio API key.") }
        if key.value != stored?.value { try await checkNewKey(key, insteadOf: stored, except: address) }

        let account = try await connector.signInThroughComposio(to: address, key: key, openSignIn: openSignIn)

        return try await uninterrupted { [self] in
            // Read again, because signing in can take minutes and another device may have changed it.
            let old = try await connection(of: address)
            let new = MailboxConnection.composio(account: account)
            do {
                if key.value != stored?.value { try await secrets.save(key, for: .composioKey) }
                try await storage.connectMailbox(address, through: new)
            } catch {
                if key.value != stored?.value {
                    if let stored {
                        try await secrets.save(stored, for: .composioKey)
                    } else {
                        try await secrets.remove(.composioKey)
                    }
                }
                if old != new {
                    do {
                        try await connector.removeFromComposio(account, key: key, revoking: false)
                    } catch _ {
                        throw LeftoverAccess.composio(address).added(to: error)
                    }
                }
                throw error
            }
            let leftover = await giveUp(old, of: address, for: new, composioKeys: [stored, key].compactMap(\.self))
            return try await change(address, leftover)
        }
    }

    // MARK: The key

    /// Whether this device has a Composio API key.
    public func hasComposioKey() async throws -> Bool { try await secrets.secret(.composioKey) != nil }

    /// Keeps a Composio API key instead of any earlier one, once Composio has accepted it. Throws
    /// `ComposioKeyError.otherProject` rather than breaking a Mailbox that is connected with the earlier one.
    public func saveComposioKey(_ key: Secret) async throws {
        let key = key.trimmed
        try await checkNewKey(key, insteadOf: try await secrets.secret(.composioKey), except: nil)
        try await secrets.save(key, for: .composioKey)
    }

    /// Forgets the Composio API key on all devices. Not while a Mailbox needs it: nothing could take the access back
    /// from Composio then.
    public func removeComposioKey() async throws {
        let users = try await mailboxes().filter(\.isThroughComposio).map(\.address)
        guard users.isEmpty else { throw ComposioKeyError.inUse(users) }
        try await secrets.remove(.composioKey)
    }

    /// - Parameter address: a Mailbox that is about to get a new connection anyway.
    private func checkNewKey(_ key: Secret, insteadOf old: Secret?, except address: ConnectedMailbox.ID?) async throws {
        try await connector.checkComposioKey(key)
        for mailbox in try await mailboxes() where mailbox.isThroughComposio && mailbox.address != address {
            if try await opens(mailbox, with: key) { continue }
            // Without the old key on this device, it may still work on another one.
            if let old, try await !opens(mailbox, with: old) { continue }
            throw ComposioKeyError.otherProject(mailbox.address)
        }
    }

    private func opens(_ mailbox: ConnectedMailbox, with key: Secret) async throws -> Bool {
        let gmail = try await connector.open(mailbox, secret: key)
        do {
            try await closing(gmail) { try await gmail.checkAccess() }
            return true
        } catch MailboxError.signInRefused {
            return false
        }
    }

    // MARK: Giving up access

    /// Forgets the app password or takes the access back from Composio, after a Mailbox got another connection or none.
    /// - Returns: what couldn't be given up.
    func giveUp(
        _ old: MailboxConnection?, of address: ConnectedMailbox.ID, for new: MailboxConnection?, composioKeys: [Secret]
    ) async -> LeftoverAccess? {
        guard let old, old != new else { return nil }
        switch old {
        case .appPassword:
            do {
                try await secrets.remove(.appPassword(address))
                return nil
            } catch {
                return .appPassword(address)
            }
        case .composio(let account):
            // Revoking would end a new connection to the same Google account too.
            let isLast = if case .composio = new { false } else { true }
            for key in composioKeys {
                do {
                    try await connector.removeFromComposio(account, key: key, revoking: isLast)
                    return nil
                } catch {}
            }
            return .composio(address)
        }
    }
}

/// What came of connecting a Mailbox or switching its connection.
public struct MailboxChange: Sendable {
    public let mailbox: ConnectedMailbox
    /// Access through the earlier connection that couldn't be given up, for the owner to deal with.
    public let leftovers: [LeftoverAccess]
}

/// Access to a Mailbox that is no longer used but may still exist somewhere.
public enum LeftoverAccess: Hashable, Sendable {
    /// Composio may still hold the access to the Mailbox with this address.
    case composio(ConnectedMailbox.ID)
    /// The app password of the Mailbox with this address is still in the Keychain.
    case appPassword(ConnectedMailbox.ID)

    public var explanation: String {
        switch self {
        case .composio(let address):
            """
            Composio couldn't be told to give up its access to \(address), so it may still have it. Delete the Gmail \
            connection in your Composio project, or remove Composio's access in your Google account.
            """
        case .appPassword(let address):
            """
            The old app password for \(address) couldn't be removed from the Keychain. Delete it in your Google \
            account, and it stops working everywhere.
            """
        }
    }

    /// For a change that failed and couldn't be undone completely.
    func added(to error: any Error) -> MailboxError {
        .unexpectedResponse("\(error.localizedDescription) \(explanation)")
    }
}

public enum ComposioKeyError: Error, Equatable {
    /// The key can't use the connection of this Mailbox, which the key before it can.
    case otherProject(ConnectedMailbox.ID)
    /// These Mailboxes need the key.
    case inUse([ConnectedMailbox.ID])
}

extension ComposioKeyError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .otherProject(let address):
            """
            This key can't use the Composio connection of \(address), so it seems to be for another Composio project. \
            Use a key of the same project, or first switch \(address) to an app password or disconnect it.
            """
        case .inUse(let addresses):
            """
            \(addresses.formatted(.list(type: .and))) still \(addresses.count == 1 ? "uses" : "use") this key. \
            First switch to an app password or disconnect, so that Composio gives up its access.
            """
        }
    }
}

extension ConnectedMailbox {
    public var isThroughComposio: Bool { if case .composio = connection { true } else { false } }
}

extension Secret {
    /// Without the spaces and line breaks that copying can add.
    fileprivate var trimmed: Secret { Secret(value.trimmingCharacters(in: .whitespacesAndNewlines)) }
}
