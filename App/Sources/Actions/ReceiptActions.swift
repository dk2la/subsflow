import SubsflowCore
import SwiftUI

extension AppAction {
    /// Mailboxes, their Scans and the review list.
    static let receiptActions: [AppAction] = [
        AppAction(title: "Connect a Mailbox…", group: .receipts, icon: .plus) { $0.connectMailbox() },
        AppAction(
            title: "Scan now", group: .receipts, icon: .mail,
            isAvailable: { !$0.idleMailboxes.isEmpty }
        ) { $0.scanNow() },
        AppAction(
            title: "Stop Scanning", group: .receipts, icon: .close,
            isAvailable: { !$0.library.scans.activity.isEmpty }
        ) { workspace in
            for address in workspace.library.scans.activity.keys { workspace.library.scans.stop(address) }
        },
        AppAction(
            title: "Confirm Finding…", group: .receipts, icon: .check, isAvailable: { $0.focusedFinding != nil }
        ) { workspace in
            if let finding = workspace.focusedFinding { workspace.confirm(finding) }
        },
        AppAction(
            title: "Fill in Receipt…", group: .receipts, icon: .pencil, isAvailable: { $0.focusedUnreadable != nil }
        ) { workspace in
            if let receipt = workspace.focusedUnreadable { workspace.fillIn(receipt) }
        },
        AppAction(
            title: "Dismiss", group: .receipts, icon: .close, hotkeys: [.key("d")],
            isAvailable: { $0.focusedFinding != nil || $0.focusedUnreadable != nil }
        ) { workspace in
            if let finding = workspace.focusedFinding { workspace.dismiss(finding) }
            if let receipt = workspace.focusedUnreadable { workspace.dismiss(receipt) }
        },
        AppAction(
            title: "Send this email to OpenRouter", group: .receipts, icon: .sparkles,
            isAvailable: { $0.sendableReceipt != nil }
        ) { workspace in
            if let receipt = workspace.sendableReceipt { workspace.library.openRouter.send(receipt) }
        },
        AppAction(
            title: "Open the original email", group: .receipts, icon: .externalLink,
            isAvailable: { $0.focusedEmail != nil }
        ) { $0.openEmail() },
    ]
}

extension Workspace {
    fileprivate var sendableReceipt: UnreadableReceipt? {
        focusedUnreadable.flatMap { library.openRouter.sending.contains($0.link) ? nil : $0 }
    }

    fileprivate var idleMailboxes: [ConnectedMailbox] {
        library.scans.mailboxes.filter { library.scans.activity[$0.id] == nil }
    }

    fileprivate var focusedEmail: URL? { focusedFinding?.latest.link ?? focusedUnreadable?.link }

    /// Opens what the keyboard is on in the review list: its details, to correct and confirm them.
    func openFocusedEntry() {
        if let focusedFinding { confirm(focusedFinding) }
        if let focusedUnreadable { fillIn(focusedUnreadable) }
    }

    fileprivate func openEmail() {
        if let focusedEmail { openInBrowser(focusedEmail) }
    }

    /// The first Scan needs a time range, so that is the next question.
    func connectMailbox() {
        let scans = library.scans
        present { [self] in
            ConnectMailboxDialog(
                address: nil, connect: { self.askScanRange(of: [try await scans.connect($0, appPassword: $1)]) },
                close: self.dismiss)
        }
    }

    /// Scans every Mailbox, and shows how far it is. Asks how far back to go for those not Scanned yet.
    fileprivate func scanNow() {
        let mailboxes = idleMailboxes
        go(to: .screen(.mailboxes))
        for mailbox in mailboxes where mailbox.lastScan != nil { library.scans.start(mailbox.id) }
        askScanRange(of: mailboxes.filter { $0.lastScan == nil }.map(\.id)[...])
    }

    /// Asks for one Mailbox after another.
    private func askScanRange(of addresses: ArraySlice<ConnectedMailbox.ID>) {
        guard let address = addresses.first else { return dismiss() }
        present { [self] in
            ScanRangeDialog(
                address: address, scan: { self.library.scans.start(address, $0) },
                close: { self.askScanRange(of: addresses.dropFirst()) })
        }
    }

    /// Shows the details of a Finding, to correct and confirm them.
    func confirm(_ finding: Finding) {
        let scans = library.scans
        present { [self] in
            SubscriptionDialog(
                confirming: finding,
                draft: SubscriptionDraft(
                    confirming: scans.details(of: finding), kind: finding.kind, today: library.today),
                save: { try await scans.confirm(finding.id, as: $0, state: $1) },
                saveUsage: { try await scans.confirm(finding.id, as: $0, amount: $1) }, close: self.dismiss)
        }
    }

    func fillIn(_ receipt: UnreadableReceipt) {
        let scans = library.scans
        present { [self] in
            SubscriptionDialog(
                fillingIn: receipt,
                draft: SubscriptionDraft(
                    confirming: scans.details(of: receipt), kind: .subscription, today: library.today),
                save: { try await scans.confirm(receipt, as: $0, state: $1) },
                saveUsage: { details, amount in
                    // The dialog asks for the amount, because nothing was read.
                    guard let amount else { return }
                    try await scans.confirm(receipt, as: details, amount: amount)
                }, close: self.dismiss)
        }
    }

    func dismiss(_ finding: Finding) { attempt { try await self.library.scans.dismiss(finding) } }

    func dismiss(_ receipt: UnreadableReceipt) { attempt { try await self.library.scans.dismiss(receipt) } }
}
