import SubsflowCore
import SwiftUI

/// The settings for Mailboxes connected through Composio.
struct ComposioSettings: View {
    @Environment(Library.self) private var library
    @Environment(Workspace.self) private var workspace

    var body: some View {
        let hasKey = library.scans.hasComposioKey
        VStack(alignment: .leading, spacing: 8) {
            RowGroup(title: "Composio") {
                SettingRow(
                    title: "API key",
                    detail: hasKey
                        ? "Kept in the Keychain and synced through iCloud Keychain."
                        : "This device has none. It is only needed for Mailboxes that you connect through Composio."
                ) {
                    if hasKey {
                        ThemeMenu(entries: [
                            .item("Replace…", action: workspace.enterComposioKey),
                            .item("Remove…", isDestructive: true, action: workspace.removeComposioKey),
                        ]) { Text("Change") }
                        .buttonStyle(.theme(.outline, size: .small))
                        .accessibilityLabel("Change the Composio key")
                    } else {
                        Button("Add…", action: workspace.enterComposioKey)
                            .buttonStyle(.theme(.outline, size: .small))
                            .accessibilityLabel("Add a Composio key")
                    }
                }
            }
            if let problem = library.scans.composioKeyProblem { ProblemText(text: problem) }
        }
    }
}

struct ComposioKeyDialog: View {
    let isReplacing: Bool
    let save: (Secret) async throws -> Void
    let close: () -> Void

    var body: some View {
        KeyDialog(
            title: isReplacing ? "Replace the Composio key" : "Add a Composio key",
            message: isReplacing
                ? "Use a key of the same Composio project, or Mailboxes connected through it stop working."
                : "Then you can connect Mailboxes by signing in with Google through Composio.",
            save: save, close: close
        ) { ComposioKeyField(key: $0, startsFocused: true) }
    }
}

struct RemoveComposioKeyDialog: View {
    let remove: () async throws -> Void
    let close: () -> Void

    var body: some View {
        RemoveKeyDialog(title: "Remove the Composio key?", remove: remove, close: close) {
            VStack(alignment: .leading, spacing: 4) {
                NoteText(text: "The key itself keeps working until you delete it in Composio.")
                PageLink(title: "Open Composio", page: AccessPages.composio)
            }
        }
    }
}
