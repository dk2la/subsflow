import SwiftUI

/// One line of the command menu.
struct CommandRow: View {
    let item: CommandItem
    let isHighlighted: Bool
    let choose: () -> Void
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 8) {
                if let icon = item.icon {
                    Icon(icon).foregroundStyle(ThemeColor.mutedForeground)
                } else if let dot = item.dot {
                    Circle().fill(dot).frame(width: 6, height: 6).frame(width: 16, height: 16)
                }
                Text(item.title).foregroundStyle(ThemeColor.foreground).lineLimit(1)
                Spacer(minLength: 16)
                if item.isSelected { Icon(.check, size: 14).foregroundStyle(ThemeColor.foreground) }
                if let hotkey = item.hotkey { HotkeyLabel(hotkey: hotkey) }
            }
            .textStyle(isCompact ? .base : .small)
            .padding(.horizontal, 8)
            .frame(minHeight: isCompact ? 36 : 32)
            .background {
                if isHighlighted {
                    RoundedRectangle(cornerRadius: Radius.large).fill(ThemeColor.commandHighlight)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityAddTraits(item.isSelected ? .isSelected : [])
    }
}

/// The keys that work in the command menu, along its lower edge.
struct CommandHints: View {
    var body: some View {
        HStack(spacing: 12) {
            hint(["↑", "↓"], "Move")
            hint(["Enter"], "Choose")
            hint(["Esc"], "Close")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(ThemeColor.commandFooter)
        .overlay(alignment: .top) { Rectangle().fill(ThemeColor.keyCap).frame(height: 1) }
        .accessibilityHidden(true)
    }

    private func hint(_ keys: [String], _ text: String) -> some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { KeyCap($0) }
            Text(text).textStyle(.extraSmall, .medium).foregroundStyle(ThemeColor.mutedForeground)
        }
    }
}
