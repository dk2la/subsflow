import SubsflowCore
import SwiftUI

/// Takes the place of the list's title while rows are selected.
struct SelectionHeader: View {
    @Environment(Workspace.self) private var workspace

    var body: some View {
        HStack(spacing: 0) {
            Text("\(workspace.selected.count) selected")
                .textStyle(.extraSmall, .medium)
                .foregroundStyle(ThemeColor.sidebarForeground)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button { workspace.openCommandMenu() } label: { Icon(.more, size: 14) }
                .accessibilityLabel("Actions for the selection")
            Button { workspace.clearSelection() } label: { Icon(.close, size: 14) }
                .accessibilityLabel("Clear selection")
        }
        .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
    }
}
