import SubsflowCore
import SwiftUI

extension AppAction {
    /// Connecting Mailboxes and changing how they are connected.
    static let mailboxActions: [AppAction] = [
        AppAction(title: "Connect a Mailbox…", group: .receipts, icon: .plus) { $0.connectMailbox() },
        AppAction(
            title: "Switch a Mailbox's connection…", group: .receipts, icon: .sort, isAvailable: \.hasMailboxes
        ) { workspace in
            workspace.chooseMailbox("Switch the connection of…") { workspace.connect($0, through: $0.kind.other) }
        },
        AppAction(
            title: "Fix a Mailbox's connection…", group: .receipts, icon: .mail, isAvailable: \.hasMailboxes
        ) { workspace in
            workspace.chooseMailbox("Fix the connection of…") { workspace.connect($0, through: $0.kind) }
        },
        AppAction(
            title: "Disconnect a Mailbox…", group: .receipts, icon: .close, isAvailable: \.hasMailboxes
        ) { workspace in
            workspace.chooseMailbox("Disconnect…") { workspace.disconnect($0) }
        },
        AppAction(title: "Set the Composio key…", group: .receipts, icon: .settings) { $0.enterComposioKey() },
        AppAction(
            title: "Remove the Composio key…", group: .receipts, icon: .close,
            isAvailable: { $0.library.scans.hasComposioKey }
        ) { $0.removeComposioKey() },
    ]
}

extension Workspace {
    fileprivate var hasMailboxes: Bool { !library.scans.mailboxes.isEmpty }

    /// Asks which Mailbox, unless there is only one.
    /// - Parameter mailboxes: those to choose from. Nil for all.
    func chooseMailbox(
        _ prompt: String, among mailboxes: [ConnectedMailbox]? = nil, _ then: @escaping (ConnectedMailbox) -> Void
    ) {
        let mailboxes = mailboxes ?? library.scans.mailboxes
        if mailboxes.count == 1 { return then(mailboxes[0]) }
        choose(
            prompt, mailboxes.map { mailbox in CommandItem(title: mailbox.address, icon: .mail) { then(mailbox) } })
    }

    func connectMailbox() { showConnecting(nil, through: .appPassword) }

    /// Switches a Mailbox to a connection, or makes the one it has work again.
    func connect(_ mailbox: ConnectedMailbox, through kind: ConnectionKind) { showConnecting(mailbox, through: kind) }

    private func showConnecting(_ mailbox: ConnectedMailbox?, through kind: ConnectionKind) {
        present { [self] in
            ConnectMailboxDialog(
                mailbox: mailbox, kind: kind,
                // The first Scan needs a time range, so that is the next question. The Mailbox may have been known.
                connected: { address in
                    // That screen says which access couldn't be given up.
                    if !self.library.scans.leftovers.isEmpty { self.go(to: .screen(.mailboxes)) }
                    let isScanned = self.library.scans.mailboxes.first { $0.id == address }?.lastScan != nil
                    if isScanned { self.dismiss() } else { self.askScanRange(of: [address]) }
                },
                close: self.dismiss)
        }
    }

    func disconnect(_ mailbox: ConnectedMailbox) {
        present { [self] in
            DisconnectDialog(
                mailbox: mailbox, disconnect: { try await self.library.scans.disconnect(mailbox.id) }, close: self.dismiss)
        }
    }

    func enterComposioKey() {
        present { [self] in
            ComposioKeyDialog(
                isReplacing: library.scans.hasComposioKey,
                save: { key in
                    try await self.library.scans.saveComposioKey(key)
                    self.dismiss()
                }, close: self.dismiss)
        }
    }

    func removeComposioKey() {
        present { [self] in
            RemoveComposioKeyDialog(remove: self.library.scans.removeComposioKey, close: self.dismiss)
        }
    }
}
