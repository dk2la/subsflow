import SubsflowCore
import SwiftUI

/// Connects a Mailbox either way. For a connected one, it switches the connection or makes it work again.
struct ConnectMailboxDialog: View {
    /// Nil for a new Mailbox.
    let mailbox: ConnectedMailbox?
    @State var kind: ConnectionKind
    /// Goes on with the address the Mailbox is listed under.
    let connected: (ConnectedMailbox.ID) -> Void
    let close: () -> Void
    @Environment(Library.self) private var library
    @Environment(\.openURL) private var openURL
    @State private var typedAddress = ""
    @State private var password = ""
    @State private var key = ""
    /// Nil until it is known.
    @State private var hasKey: Bool?
    @State private var wantsOtherKey = false
    @State private var problem: String?
    @State private var phase = Phase.editing
    @State private var task: Task<Void, Never>?

    private enum Phase: Equatable {
        case editing
        case checking
        /// The owner is signing in on this page.
        case signingIn(URL)
        /// Taking back what was begun.
        case stopping
    }

    private var address: String { mailbox?.address ?? typedAddress }
    private var isSwitching: Bool { mailbox.map { $0.kind != kind } ?? false }
    private var needsKey: Bool { hasKey == false || wantsOtherKey }

    var body: some View {
        ThemeDialog(
            title: mailbox == nil ? "Connect a Mailbox" : isSwitching ? "Switch the connection" : "Fix the connection",
            message: (mailbox.map { "For \($0.address). " } ?? "")
                + "Either way, Subsflow only reads email. You can switch at any time.",
            actions: [
                DialogAction(
                    title: phase == .stopping ? "Stopping…" : "Cancel", isDisabled: phase == .stopping, perform: cancel),
                DialogAction(
                    title: mainAction, variant: .primary, isDisabled: phase != .editing || !isComplete, perform: submit),
            ],
            close: cancel
        ) {
            if case .signingIn(let page) = phase {
                waiting(page)
            } else {
                Group {
                    ConnectionChoice(kind: $kind)
                    if mailbox == nil { addressField }
                    switch kind {
                    case .appPassword: passwordField
                    case .composio: keyField
                    }
                    if let mailbox, isSwitching {
                        NoteText(text: "Everything already found stays, and nothing is added twice.")
                        OldAccessNote(connection: mailbox.connection)
                    }
                }
                .disabled(phase != .editing)
            }
            if let problem { ProblemText(text: problem) }
        }
        .task {
            do {
                hasKey = try await library.scans.hasComposioKey()
            } catch {
                (hasKey, problem) = (false, error.localizedDescription)
            }
        }
    }

    // MARK: Fields

    private var addressField: some View {
        LabeledField(label: "Gmail address") {
            ThemeTextField(label: "Gmail address", text: $typedAddress, startsFocused: true)
                .autocorrectionDisabled()
                #if os(iOS)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                #endif
        }
    }

    @ViewBuilder private var passwordField: some View {
        LabeledField(label: "App password") {
            ThemeTextField(label: "App password", text: $password, startsFocused: mailbox != nil, isSecret: true)
        }
        VStack(alignment: .leading, spacing: 4) {
            NoteText(
                text: "An app password is 16 letters that Google makes for one app. It is kept in the Keychain and "
                    + "synced through iCloud Keychain.")
            PageLink(title: "Create one in your Google account", page: AccessPages.appPasswords)
        }
    }

    @ViewBuilder private var keyField: some View {
        if needsKey {
            ComposioKeyField(key: $key)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                NoteText(text: "Uses the Composio key in your Keychain.")
                Button("Use another key") { wantsOtherKey = true }
                    .buttonStyle(.theme(.outline, size: .small))
            }
        }
        if mailbox != nil, !isSwitching {
            NoteText(text: "If the connection still works, you don't have to sign in again.")
        }
    }

    @ViewBuilder private func waiting(_ page: URL) -> some View {
        NoteText(
            text: "Sign in with Google as \(address) in your browser and allow access. Then come back here: Subsflow "
                + "notices by itself. The page works for 10 minutes.")
        Button("Open the page again") { openURL(page) }
            .buttonStyle(.theme(.outline, size: .small))
    }

    // MARK: Actions

    private var isComplete: Bool {
        guard !address.isEmpty else { return false }
        return switch kind {
        case .appPassword: !password.isEmpty
        case .composio: hasKey != nil && (!needsKey || !key.isEmpty)
        }
    }

    private var mainAction: String {
        switch phase {
        case .editing: kind == .composio ? "Sign in with Google" : isSwitching ? "Switch" : mailbox == nil ? "Connect" : "Save"
        case .checking: "Checking…"
        case .signingIn: "Waiting for Google…"
        case .stopping: "Stopping…"
        }
    }

    /// Goes back to the fields first if something is under way.
    private func cancel() {
        guard phase != .editing else { return close() }
        phase = .stopping
        task?.cancel()
    }

    private func submit() {
        guard phase == .editing else { return }
        (phase, problem) = (.checking, nil)
        // Not tied to the view, so it goes on while the owner is in the browser.
        task = Task {
            do {
                let id =
                    switch kind {
                    case .appPassword: try await library.scans.connect(address, appPassword: Secret(password))
                    case .composio: try await signIn()
                    }
                connected(id)
            } catch is CancellationError {
                // The owner knows.
            } catch {
                problem = error.localizedDescription
            }
            phase = .editing
        }
    }

    private func signIn() async throws -> ConnectedMailbox.ID {
        try await library.scans.connectThroughComposio(address, key: needsKey ? Secret(key) : nil) { page in
            await MainActor.run {
                guard phase == .checking else { return }
                phase = .signingIn(page)
                openURL(page)
            }
        }
    }
}

/// Where the owner enters a Composio API key.
struct ComposioKeyField: View {
    @Binding var key: String
    var startsFocused = false

    var body: some View {
        LabeledField(label: "Composio API key") {
            ThemeTextField(label: "Composio API key", text: $key, startsFocused: startsFocused, isSecret: true)
        }
        VStack(alignment: .leading, spacing: 4) {
            NoteText(
                text: "In Composio, open Settings, then Project Settings, and copy the key under API Keys. It is kept in "
                    + "the Keychain and synced through iCloud Keychain until you remove it in Subsflow's settings.")
            PageLink(title: "Open Composio", page: AccessPages.composio)
        }
    }
}
