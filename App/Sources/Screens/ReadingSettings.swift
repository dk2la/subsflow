import SubsflowCore
import SwiftUI

/// The settings for what reads Receipts, with everything about OpenRouter.
struct ReadingSettingsGroup: View {
    @Environment(Library.self) private var library
    @Environment(Workspace.self) private var workspace

    private var openRouter: OpenRouterAccess { library.openRouter }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RowGroup(title: "Reading Receipts") {
                SettingRow(title: "Read Receipts with", detail: readerDetail) {
                    ThemeSelect(
                        label: "Read Receipts with", value: openRouter.settings.reader.name,
                        entries: [ReaderChoice.onDevice, .openRouter].map { reader in
                            .choice(reader.name, isSelected: reader == openRouter.settings.reader) {
                                Task { await openRouter.choose(reader) }
                            }
                        }
                    )
                    .frame(width: 144)
                }
                SettingRow(
                    title: "OpenRouter key", detail: "Kept in the Keychain and synced through iCloud Keychain."
                ) {
                    if openRouter.hasKey {
                        ThemeMenu(entries: [
                            .item("Replace…") { workspace.enterOpenRouterKey() }, .separator,
                            .item("Remove…", isDestructive: true) { workspace.removeOpenRouterKey() },
                        ]) {
                            Text("Added")
                            Icon(.chevronDown).foregroundStyle(ThemeColor.mutedForeground)
                        }
                        .buttonStyle(.theme(.outline, size: .small))
                        .accessibilityLabel("OpenRouter key, added")
                    } else {
                        Button("Add…") { workspace.enterOpenRouterKey() }
                            .buttonStyle(.theme(.outline, size: .small))
                            .accessibilityLabel("Add an OpenRouter key")
                    }
                }
                SettingRow(title: "OpenRouter model", detail: modelDetail) {
                    Button(openRouter.settings.model == nil ? "Choose…" : "Change…") { workspace.chooseOpenRouterModel() }
                        .buttonStyle(.theme(.outline, size: .small))
                        .accessibilityLabel("Choose an OpenRouter model")
                        .disabled(!openRouter.hasKey)
                }
                if openRouter.settings.reader == .onDevice {
                    SettingRow(
                        title: "Send unreadable Receipts automatically",
                        detail: "During a Scan, an email that the on-device model can't read goes to OpenRouter."
                    ) {
                        ThemeToggle(
                            label: "Send unreadable Receipts automatically", isOn: openRouter.settings.sendsUnreadable
                        ) { isOn in Task { await openRouter.sendUnreadable(automatically: isOn) } }
                    }
                }
            }
            if let problem = openRouter.problem ?? openRouter.keyProblem { ProblemText(text: problem) }
            NoteText(
                text: "OpenRouter gets only emails that look like Receipts, through providers that don't store them. "
                    + "The key works on all your devices. The other choices are for this \(deviceName) only.")
        }
    }

    private var readerDetail: String {
        switch openRouter.settings.reader {
        case .onDevice: "Apple's model, private and free. It can't read Thai or Russian."
        case .openRouter: "Every email that looks like a Receipt is sent to the model you chose."
        }
    }

    private var modelDetail: String {
        openRouter.settings.model ?? (openRouter.hasKey ? "Not chosen yet." : "Add a key first.")
    }
}

extension ReaderChoice {
    var name: String {
        switch self {
        case .onDevice: "On-device"
        case .openRouter: "OpenRouter"
        }
    }
}
