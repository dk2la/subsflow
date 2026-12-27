import SubsflowCore
import SwiftUI

/// The connected Mailboxes: connecting them, Scanning them, and what went wrong with each.
struct MailboxesView: View {
    let back: (() -> Void)?
    @Environment(Library.self) private var library
    @State private var dialog: OpenDialog?

    private enum OpenDialog {
        case connect
        case newPassword(ConnectedMailbox.ID)
        case scan(ConnectedMailbox.ID)
        case disconnect(ConnectedMailbox.ID)
    }

    private var scans: Scans { library.scans }

    var body: some View {
        ScreenLayout(screen: .mailboxes, back: back) {
            Button { dialog = .connect } label: {
                Icon(.plus)
                Text("Connect")
            }
            .buttonStyle(.theme(.outline, size: .small))
            .accessibilityLabel("Connect a Mailbox")
        } content: {
            if let problem = scans.readerProblem {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Receipts can't be read yet")
                        .textStyle(.small, .medium)
                        .foregroundStyle(ThemeColor.warning)
                    NoteText(text: problem)
                    if library.openRouter.settings.reader == .onDevice {
                        NoteText(text: "You can also read them with OpenRouter. Choose it in Settings.")
                    }
                }
            }
            if let problem = library.problem { ProblemText(text: problem) }
            if scans.mailboxes.isEmpty {
                NoteText(text: "No Mailboxes yet. Connect one to find Subscriptions in its Receipts.")
            } else {
                RowGroup(title: "Connected") {
                    ForEach(scans.mailboxes) { mailbox in
                        MailboxRow(
                            mailbox: mailbox, activity: scans.activity[mailbox.id],
                            problem: scans.problems[mailbox.id],
                            scan: { scan(mailbox) }, stop: { scans.stop(mailbox.id) }, menu: menu(for: mailbox))
                    }
                }
            }
            NoteText(text: "Subsflow only reads email. It never changes or deletes any, and doesn't keep its text.")
        }
        .themeDialog(isPresented: dialog != nil) {
            switch dialog {
            case .connect:
                // The first Scan needs a time range, so that is the next question.
                ConnectMailboxDialog(
                    address: nil, connect: { dialog = .scan(try await scans.connect($0, appPassword: $1)) },
                    close: { dialog = nil })
                    .id("connect")
            case .newPassword(let address):
                ConnectMailboxDialog(
                    address: address,
                    connect: {
                        _ = try await scans.connect($0, appPassword: $1)
                        dialog = nil
                    }, close: { dialog = nil })
            case .scan(let address):
                ScanRangeDialog(
                    address: address, scan: { scans.start(address, $0) }, close: { dialog = nil })
            case .disconnect(let address):
                DisconnectDialog(
                    address: address, disconnect: { try await scans.disconnect(address) }, close: { dialog = nil })
            case nil: EmptyView()
            }
        }
    }

    private func scan(_ mailbox: ConnectedMailbox) {
        if mailbox.lastScan == nil { dialog = .scan(mailbox.id) } else { scans.start(mailbox.id) }
    }

    private func menu(for mailbox: ConnectedMailbox) -> [MenuEntry] {
        [
            .item("Scan a time range…") { dialog = .scan(mailbox.id) },
            .item("New app password…") { dialog = .newPassword(mailbox.id) },
            .separator,
            .item("Disconnect…", isDestructive: true) { dialog = .disconnect(mailbox.id) },
        ]
    }
}

private struct MailboxRow: View {
    let mailbox: ConnectedMailbox
    let activity: Scans.Activity?
    let problem: String?
    let scan: () -> Void
    let stop: () -> Void
    let menu: [MenuEntry]
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(mailbox.address)
                    .textStyle(.small, .medium)
                    .foregroundStyle(ThemeColor.foreground)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(status)
                    .textStyle(.extraSmall)
                    .monospacedDigit()
                    .foregroundStyle(ThemeColor.mutedForeground)
                if let problem { ProblemText(text: problem) }
            }
            Spacer(minLength: 0)
            switch activity {
            case .scanning:
                Button("Stop", action: stop)
                    .buttonStyle(.theme(.outline, size: .small))
                    .accessibilityLabel("Stop Scanning \(mailbox.address)")
            case .waiting: EmptyView()
            case nil:
                Button(mailbox.lastScan == nil ? "Scan…" : "Scan now", action: scan)
                    .buttonStyle(.theme(.outline, size: .small))
                    .accessibilityLabel("Scan \(mailbox.address)")
            }
            ThemeMenu(entries: menu) { Icon(.more) }
                .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                .accessibilityLabel("More actions for \(mailbox.address)")
        }
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }

    private var status: String {
        switch activity {
        case .waiting: "Waiting for another Scan"
        case .scanning(let progress?): "Scanning \(progress.done) of \(progress.total) emails"
        case .scanning(nil): "Looking for emails"
        case nil: mailbox.lastScan.map { "App password · Last Scan \($0.momentText)" } ?? "App password · Not Scanned yet"
        }
    }
}
