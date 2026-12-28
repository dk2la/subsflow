import SubsflowCore
import SwiftUI

/// Takes the place of the list's title while rows are selected, or while a tap selects them.
struct SelectionHeader: View {
    @Environment(Workspace.self) private var workspace

    var body: some View {
        HStack(spacing: 0) {
            Text(workspace.selected.isEmpty ? "Select Subscriptions" : "\(workspace.selected.count) selected")
                .textStyle(.extraSmall, .medium)
                .foregroundStyle(ThemeColor.sidebarForeground)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if AppAction.merge.isAvailable(workspace) {
                Button("Merge…") { AppAction.merge.perform(workspace) }
                    .buttonStyle(.theme(.ghostMuted, size: .small))
            }
            Button { workspace.openCommandMenu() } label: { Icon(.more, size: 14) }
                .disabled(workspace.selected.isEmpty)
                .accessibilityLabel("Actions for the selection")
            Button { workspace.clearSelection() } label: { Icon(.close, size: 14) }
                .accessibilityLabel("Clear selection")
        }
        .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
    }
}
