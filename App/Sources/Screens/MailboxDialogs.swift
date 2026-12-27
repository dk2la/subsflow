import SubsflowCore
import SwiftUI

/// Asks how far back to Scan.
struct ScanRangeDialog: View {
    let address: ConnectedMailbox.ID
    let scan: (ScanRange) -> Void
    let close: () -> Void
    @State private var choice = 2

    private static let choices = [
        ("The last 30 days", 30), ("The last 3 months", 92), ("The last 6 months", 183), ("The last year", 366),
        ("The last 2 years", 731), ("The last 5 years", 1827),
    ]

    var body: some View {
        ThemeDialog(
            title: "Scan for Receipts", message: "In \(address).",
            actions: [
                DialogAction(title: "Not now", perform: close),
                DialogAction(title: "Scan", variant: .primary) {
                    scan(.last(days: Self.choices[choice].1))
                    close()
                },
            ],
            close: close
        ) {
            LabeledField(label: "Time range") {
                ThemeSelect(
                    label: "Time range", value: Self.choices[choice].0,
                    entries: Self.choices.indices.map { index in
                        .choice(Self.choices[index].0, isSelected: choice == index) { choice = index }
                    })
            }
            NoteText(text: "To find yearly Subscriptions, choose at least a year. A longer range takes more time.")
        }
    }
}

struct DisconnectDialog: View {
    let mailbox: ConnectedMailbox
    let disconnect: () async throws -> Void
    let close: () -> Void
    @State private var problem: String?
    @State private var isDisconnecting = false

    var body: some View {
        ThemeDialog(
            title: "Disconnect this Mailbox?", message: mailbox.address,
            actions: [
                DialogAction(title: "Cancel", perform: close),
                DialogAction(
                    title: isDisconnecting ? "Disconnecting…" : "Disconnect", variant: .primary,
                    isDisabled: isDisconnecting
                ) {
                    isDisconnecting = true
                    Task {
                        defer { isDisconnecting = false }
                        do {
                            try await disconnect()
                            close()
                        } catch {
                            problem = error.localizedDescription
                        }
                    }
                },
            ],
            close: close
        ) {
            NoteText(text: "Subsflow stops Scanning it. Everything already found stays.")
            OldAccessNote(connection: mailbox.connection)
            if mailbox.isThroughComposio {
                NoteText(text: "Your Composio key stays in the Keychain. You can remove it in Settings.")
            }
            if let problem { ProblemText(text: problem) }
        }
    }
}
