import Foundation

/// A Mailbox the owner connected. Holds no password or key.
public struct ConnectedMailbox: Hashable, Sendable, Identifiable {
    /// The Gmail address in lower case. It stays the same whichever connection is used.
    public let address: String
    public var connection: MailboxConnection
    /// The time up to which everything has been Scanned. Nil before the first Scan.
    public var lastScan: Date?

    public var id: String { address }

    public init(address: String, connection: MailboxConnection, lastScan: Date? = nil) {
        self.address = address
        self.connection = connection
        self.lastScan = lastScan
    }
}

/// How a Mailbox is reached, chosen for each one. The raw values are stored, so they never change.
public enum MailboxConnection: String, Hashable, Sendable {
    /// IMAP with an app password. Only the owner's devices hold the access.
    case appPassword

    /// The password or key it needs.
    func secretKey(for address: String) -> SecretKey {
        switch self {
        case .appPassword: .appPassword(address)
        }
    }
}

/// Makes the connection that a Mailbox uses.
public protocol MailboxConnector: Sendable {
    /// Returns the Mailbox without checking yet whether it can be reached. The core closes it after use.
    func open(_ mailbox: ConnectedMailbox, secret: Secret) async throws -> any Mailbox
}

/// For uses of the core that connect no Mailboxes, such as the Mac tool.
public struct NoConnector: MailboxConnector {
    public init() {}

    public func open(_ mailbox: ConnectedMailbox, secret: Secret) throws -> any Mailbox {
        throw MailboxError.unreachable("Mailboxes can't be connected here.")
    }
}

/// Where the core keeps the list of connected Mailboxes.
public protocol MailboxStorage: Sendable {
    /// Every connected Mailbox, in any order.
    func mailboxes() async throws -> [ConnectedMailbox]

    /// Adds a Mailbox, or changes the connection of one that is there.
    func connectMailbox(_ address: ConnectedMailbox.ID, through connection: MailboxConnection) async throws

    /// Its last Scan is kept, in case it is connected again.
    func disconnectMailbox(_ address: ConnectedMailbox.ID) async throws

    /// Doesn't connect a Mailbox that was disconnected in the meantime.
    func saveLastScan(of address: ConnectedMailbox.ID, _ time: Date) async throws
}

public enum GmailAddress {
    /// The same for every way to write one Gmail address: Google ignores case and dots in the name, and
    /// `googlemail.com` is another name for `gmail.com`.
    public static func canonical(_ address: String) -> String {
        let address = trimmed(address)
        guard let at = address.lastIndex(of: "@") else { return address }
        guard ["gmail.com", "googlemail.com"].contains(address[address.index(after: at)...]) else { return address }
        return address[..<at].replacing(".", with: "") + "@gmail.com"
    }

    /// As it is stored.
    static func trimmed(_ address: String) -> String {
        address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func isValid(_ address: String) -> Bool { address.wholeMatch(of: /[^@\s]+@[^@\s]+/) != nil }
}
