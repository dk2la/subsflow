import SwiftUI

/// Every hotkey, from the same list as the command menu.
struct HotkeyList: View {
    let close: () -> Void
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        ThemeDialog(
            title: "Hotkeys", message: "Single-letter hotkeys are off while you type in a text field.",
            actions: [DialogAction(title: "Done", variant: .primary, perform: close)], close: close
        ) {
            if isCompact {
                groups(AppAction.Group.allCases)
            } else {
                // Side by side, so that all of them usually fit without scrolling.
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 16) { groups([.add, .subscription, .receipts, .goTo]) }
                    VStack(alignment: .leading, spacing: 16) { groups([.view, .export, .edit, .help]) }
                }
            }
        }
    }

    private func groups(_ groups: [AppAction.Group]) -> some View {
        ForEach(groups.filter { !withHotkeys($0).isEmpty }, id: \.self) { group in
            VStack(alignment: .leading, spacing: 4) {
                Text(group.title)
                    .textStyle(.extraSmall, .medium)
                    .foregroundStyle(ThemeColor.mutedForeground)
                    .accessibilityAddTraits(.isHeader)
                ForEach(withHotkeys(group)) { row($0) }
            }
        }
    }

    private func withHotkeys(_ group: AppAction.Group) -> [AppAction] {
        AppAction.all(in: group).filter { !$0.hotkeys.isEmpty }
    }

    private func row(_ action: AppAction) -> some View {
        HStack(spacing: 4) {
            Text(action.title.trimmingCharacters(in: ["…"]))
                .textStyle(.small)
                .foregroundStyle(ThemeColor.foreground)
            Spacer(minLength: 4)
            ForEach(action.hotkeys, id: \.self) { hotkey in
                if hotkey != action.hotkeys.first {
                    Text("or").textStyle(.extraSmall).foregroundStyle(ThemeColor.mutedForeground)
                }
                HotkeyLabel(hotkey: hotkey)
            }
        }
        .frame(minHeight: 28)
        .accessibilityElement(children: .combine)
    }
}
