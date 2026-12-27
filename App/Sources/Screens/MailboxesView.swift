import SubsflowCore
import SwiftUI

/// The connected Mailboxes: connecting them, Scanning them, and what went wrong with each.
struct MailboxesView: View {
    let back: (() -> Void)?
    @Environment(Library.self) private var library
    @State private var dialog: OpenDialog?

    private enum OpenDialog {
        /// Connects a new Mailbox if there is none, or else changes how this one is connected.
        case connect(ConnectedMailbox?, ConnectionKind)
        case scan(ConnectedMailbox.ID)
        case disconnect(ConnectedMailbox)
    }

    private var scans: Scans { library.scans }

    var body: some View {
        ScreenLayout(screen: .mailboxes, back: back) {
            Button { dialog = .connect(nil, .appPassword) } label: {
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
            ForEach(scans.leftovers, id: \.self) { leftover in
                LeftoverNotice(leftover: leftover) { scans.dismiss(leftover) }
            }
            if scans.mailboxes.isEmpty {
                NoteText(text: "No Mailboxes yet. Connect one to find Subscriptions in its Receipts.")
            } else {
                RowGroup(title: "Connected") {
                    ForEach(scans.mailboxes) { mailbox in
                        MailboxRow(
                            mailbox: mailbox, activity: scans.activity[mailbox.id],
                            problem: scans.problems[mailbox.id],
                            scan: { scan(mailbox) }, stop: { scans.stop(mailbox.id) },
                            connect: { dialog = .connect(mailbox, $0) }, menu: menu(for: mailbox))
                    }
                }
            }
            NoteText(text: "Subsflow only reads email. It never changes or deletes any, and doesn't keep its text.")
        }
        .themeDialog(isPresented: dialog != nil) {
            switch dialog {
            case .connect(let mailbox, let kind):
                ConnectMailboxDialog(
                    mailbox: mailbox, kind: kind,
                    // The first Scan needs a time range, so that is the next question.
                    connected: { dialog = mailbox?.lastScan == nil ? .scan($0) : nil },
                    close: { dialog = nil })
                    .id("\(mailbox?.address ?? "")/\(kind)")
            case .scan(let address):
                ScanRangeDialog(
                    address: address, scan: { scans.start(address, $0) }, close: { dialog = nil })
            case .disconnect(let mailbox):
                DisconnectDialog(
                    mailbox: mailbox, disconnect: { try await scans.disconnect(mailbox.id) }, close: { dialog = nil })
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
            .item(mailbox.kind.renewal) { dialog = .connect(mailbox, mailbox.kind) },
            .item(mailbox.kind.other.switching) { dialog = .connect(mailbox, mailbox.kind.other) },
            .separator,
            .item("Disconnect…", isDestructive: true) { dialog = .disconnect(mailbox) },
        ]
    }
}

private struct MailboxRow: View {
    let mailbox: ConnectedMailbox
    let activity: Scans.Activity?
    let problem: Scans.Problem?
    let scan: () -> Void
    let stop: () -> Void
    let connect: (ConnectionKind) -> Void
    let menu: [MenuEntry]
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            summary
            if let problem {
                ProblemText(text: problem.text)
                if problem.needsOwner {
                    HStack(spacing: 8) {
                        Button(mailbox.kind.renewal) { connect(mailbox.kind) }
                        Button("Switch…") { connect(mailbox.kind.other) }
                            .accessibilityLabel(mailbox.kind.other.switching)
                    }
                    .buttonStyle(.theme(.outline, size: .small))
                    .padding(.top, 4)
                }
            }
        }
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
    }

    private var summary: some View {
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
    }

    private var status: String {
        switch activity {
        case .waiting: "Waiting for another Scan"
        case .scanning(let progress?): "Scanning \(progress.done) of \(progress.total) emails"
        case .scanning(nil): "Looking for emails"
        case nil: "\(mailbox.kind.name) · " + (mailbox.lastScan.map { "Last Scan \($0.momentText)" } ?? "Not Scanned yet")
        }
    }
}
