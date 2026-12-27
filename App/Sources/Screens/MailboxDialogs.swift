import SubsflowCore
import SwiftUI

/// Connects a Mailbox with an app password, or gives a connected one a new password.
struct ConnectMailboxDialog: View {
    /// Nil for a new Mailbox.
    let address: ConnectedMailbox.ID?
    /// Goes on by itself if it succeeds, and what it throws is shown here.
    let connect: (String, Secret) async throws -> Void
    let close: () -> Void
    @State private var typedAddress = ""
    @State private var password = ""
    @State private var isConnecting = false
    @State private var problem: String?

    var body: some View {
        ThemeDialog(
            title: address == nil ? "Connect a Mailbox" : "New app password",
            message: address.map { "For \($0)." }
                ?? "With an app password, only your devices hold the access. Subsflow uses it only to read email.",
            actions: [
                DialogAction(title: "Cancel", perform: close),
                DialogAction(
                    title: isConnecting ? "Checking…" : address == nil ? "Connect" : "Save", variant: .primary,
                    isDisabled: isConnecting || password.isEmpty || (address ?? typedAddress).isEmpty, perform: submit),
            ],
            close: close
        ) {
            if address == nil {
                LabeledField(label: "Gmail address") {
                    ThemeTextField(label: "Gmail address", text: $typedAddress, startsFocused: true)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        #endif
                }
            }
            LabeledField(label: "App password") {
                ThemeTextField(
                    label: "App password", text: $password, startsFocused: address != nil, isSecret: true)
            }
            VStack(alignment: .leading, spacing: 4) {
                NoteText(
                    text: "An app password is 16 letters that Google makes for one app. It needs 2-Step Verification. "
                        + "It is kept in the Keychain and synced through iCloud Keychain.")
                Link("Create one in your Google account", destination: Self.appPasswords)
                    .textStyle(.small, .medium)
                    .foregroundStyle(ThemeColor.primary)
            }
            if let problem { ProblemText(text: problem) }
        }
    }

    private static let appPasswords = URL(string: "https://myaccount.google.com/apppasswords")!

    private func submit() {
        guard !isConnecting else { return }
        (isConnecting, problem) = (true, nil)
        Task {
            do {
                try await connect(address ?? typedAddress, Secret(password))
            } catch {
                problem = error.localizedDescription
            }
            isConnecting = false
        }
    }
}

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
    let address: ConnectedMailbox.ID
    let disconnect: () async throws -> Void
    let close: () -> Void
    @State private var problem: String?

    var body: some View {
        ThemeDialog(
            title: "Disconnect this Mailbox?", message: address,
            actions: [
                DialogAction(title: "Cancel", perform: close),
                DialogAction(title: "Disconnect", variant: .primary) {
                    Task {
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
            NoteText(
                text: "Subsflow stops Scanning it and forgets its app password on all your devices. "
                    + "Everything already found stays.")
            if let problem { ProblemText(text: problem) }
        }
    }
}
