import SubsflowCore

/// Opens each Mailbox through the connection the owner chose for it.
public struct GmailConnector: MailboxConnector {
    public init() {}

    public func open(_ mailbox: ConnectedMailbox, secret: Secret) -> any Mailbox {
        switch mailbox.connection {
        case .appPassword: IMAPMailbox(address: mailbox.address, password: AppPassword(secret.value))
        }
    }
}
