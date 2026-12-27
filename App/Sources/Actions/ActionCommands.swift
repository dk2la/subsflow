import SwiftUI

/// The menu bar, filled from the same list as the command menu. Its keys also work while text is being edited, so only
/// those with Command are given to it. The hotkey list shows the others.
struct ActionCommands: Commands {
    @FocusedValue(Workspace.self) private var workspace

    var body: some Commands {
        CommandGroup(before: .newItem) { ActionItems(group: .add, workspace: workspace) }
        CommandMenu("Subscription") { ActionItems(group: .subscription, workspace: workspace) }
        CommandMenu("Go") { ActionItems(group: .goTo, workspace: workspace) }
        CommandGroup(before: .toolbar) {
            ActionItems(group: .view, workspace: workspace)
            Button("Command Menu") { workspace?.openCommandMenu() }
                .keyboardShortcut("k")
                .disabled(workspace?.isPaused != false)
            Divider()
        }
        CommandGroup(replacing: .help) { ActionItems(group: .help, workspace: workspace) }
        #if os(macOS)
        // A text field has its own undo, which goes first while it is in use.
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") {
                if isEditingText {
                    NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                } else if let workspace, !workspace.isPaused, AppAction.undo.isAvailable(workspace) {
                    AppAction.undo.perform(workspace)
                }
            }
            .keyboardShortcut("z")
            Button("Redo") { NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        #endif
    }
}

private struct ActionItems: View {
    let group: AppAction.Group
    let workspace: Workspace?

    var body: some View {
        ForEach(AppAction.all(in: group).filter(\.isInMenus)) { action in
            Button(action.title) { if let workspace { action.perform(workspace) } }
                .keyboardShortcut(shortcut(action))
                .disabled(workspace.map { $0.isPaused || !action.isAvailable($0) } ?? true)
        }
    }

    private func shortcut(_ action: AppAction) -> KeyboardShortcut? {
        action.hotkeys.first { $0.modifiers.contains(.command) && !$0.isTextEditing }
            .map { KeyboardShortcut(KeyEquivalent($0.key), modifiers: $0.modifiers) }
    }
}
