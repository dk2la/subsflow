import SwiftUI

enum MenuEntry {
    case item(String, icon: IconName? = nil, shortcut: String? = nil, isDestructive: Bool = false, action: () -> Void)
    case choice(String, isSelected: Bool, action: () -> Void)
    case label(String)
    case separator

    fileprivate var action: (() -> Void)? {
        switch self {
        case let .item(_, _, _, _, action), let .choice(_, _, action): action
        case .label, .separator: nil
        }
    }
}

/// A button that opens a menu below itself. The menu is drawn by the nearest `menuHost()`.
struct ThemeMenu<Label: View>: View {
    let entries: [MenuEntry]
    var matchesButtonWidth = false
    @ViewBuilder let label: Label
    @State private var isOpen = false

    var body: some View {
        Button { isOpen.toggle() } label: { label }
            .anchorPreference(key: OpenMenuKey.self, value: .bounds) { anchor in
                isOpen
                    ? OpenMenu(
                        anchor: anchor, entries: entries, matchesButtonWidth: matchesButtonWidth,
                        close: { isOpen = false })
                    : nil
            }
    }
}

extension View {
    /// Draws the menus opened inside this view on top of it. Apply it to a view that fills the window.
    func menuHost() -> some View {
        modifier(MenuHost())
    }
}

extension EnvironmentValues {
    /// True while the nearest `menuHost()` shows a menu, which then owns Return and Esc.
    @Entry var isMenuOpen = false
}

private struct MenuHost: ViewModifier {
    @State private var isOpen = false

    func body(content: Content) -> some View {
        content
            .environment(\.isMenuOpen, isOpen)
            .overlayPreferenceValue(OpenMenuKey.self) { menu in
                GeometryReader { proxy in
                    if let menu {
                        MenuOverlay(menu: menu, button: proxy[menu.anchor], container: proxy.size)
                    }
                }
                .onChange(of: menu != nil, initial: true) { _, isPresented in isOpen = isPresented }
            }
            .transformPreference(OpenMenuKey.self) { $0 = nil }
    }
}

private struct OpenMenu {
    let anchor: Anchor<CGRect>
    let entries: [MenuEntry]
    let matchesButtonWidth: Bool
    let close: () -> Void
}

private struct OpenMenuKey: PreferenceKey {
    static var defaultValue: OpenMenu? { nil }
    static func reduce(value: inout OpenMenu?, nextValue: () -> OpenMenu?) {
        value = value ?? nextValue()
    }
}

private struct MenuOverlay: View {
    let menu: OpenMenu
    let button: CGRect
    let container: CGSize
    @State private var size: CGSize?
    @State private var highlighted: Int?
    @FocusState private var isFocused: Bool

    private let gap: CGFloat = 4
    private let margin: CGFloat = 8

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: menu.close)
                .accessibilityHidden(true)
            popup
                .fixedSize()
                .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
                .offset(origin)
                .opacity(size == nil ? 0 : 1)
        }
        .onAppear { isFocused = true }
    }

    /// Below the button and aligned to its leading edge, moved only as far as needed to stay on screen.
    private var origin: CGSize {
        let size = size ?? .zero
        let below = button.maxY + gap
        let fitsBelow = below + size.height + margin <= container.height
        return CGSize(
            width: max(margin, min(button.minX, container.width - size.width - margin)),
            height: fitsBelow ? below : max(margin, button.minY - gap - size.height))
    }

    private var popup: some View {
        VStack(spacing: 0) {
            ForEach(menu.entries.indices, id: \.self) { index in
                MenuRow(entry: menu.entries[index], isHighlighted: highlighted == index) { choose(index) }
                    .onHover { if $0 { highlighted = index } else if highlighted == index { highlighted = nil } }
            }
        }
        .padding(4)
        .frame(minWidth: menu.matchesButtonWidth ? button.width : Metrics.menuMinWidth)
        .menuSurface()
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onKeyPress(.downArrow) { move(1) }
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.return) {
            if let highlighted { choose(highlighted) }
            return .handled
        }
        .onKeyPress(.escape) {
            menu.close()
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, menu.close)
    }

    private func choose(_ index: Int) {
        menu.close()
        menu.entries[index].action?()
    }

    private func move(_ step: Int) -> KeyPress.Result {
        let choices = menu.entries.indices.filter { menu.entries[$0].action != nil }
        guard !choices.isEmpty else { return .handled }
        if let highlighted, let position = choices.firstIndex(of: highlighted) {
            self.highlighted = choices[(position + step + choices.count) % choices.count]
        } else {
            highlighted = step > 0 ? choices.first : choices.last
        }
        return .handled
    }
}

private struct MenuRow: View {
    let entry: MenuEntry
    let isHighlighted: Bool
    let choose: () -> Void
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        switch entry {
        case let .item(title, icon, shortcut, isDestructive, _):
            row {
                if let icon {
                    Icon(icon, size: isCompact ? 18 : 16)
                        .foregroundStyle(isDestructive ? ThemeColor.destructive : .mutedForeground)
                }
                Text(title).foregroundStyle(isDestructive ? ThemeColor.destructive : .foreground)
                Spacer(minLength: 16)
                if let shortcut {
                    Text(shortcut)
                        .textStyle(.extraSmall, .medium)
                        .kerning(1.2)
                        .foregroundStyle(ThemeColor.mutedForeground)
                }
            }
        case let .choice(title, isSelected, _):
            row {
                Text(title).foregroundStyle(ThemeColor.foreground)
                Spacer(minLength: 16)
                Icon(.check, size: 14)
                    .foregroundStyle(ThemeColor.foreground)
                    .opacity(isSelected ? 1 : 0)
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        case let .label(title):
            Text(title)
                .textStyle(.extraSmall, .medium)
                .foregroundStyle(ThemeColor.mutedForeground)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .separator:
            Rectangle()
                .fill(ThemeColor.border)
                .frame(height: 1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .accessibilityHidden(true)
        }
    }

    private func row(@ViewBuilder content: () -> some View) -> some View {
        Button(action: choose) {
            HStack(spacing: 8, content: content)
                .textStyle(isCompact ? .base : .small)
                .padding(.horizontal, 8)
                .frame(minHeight: isCompact ? 32 : 28)
                .background {
                    if isHighlighted { RoundedRectangle(cornerRadius: Radius.small).fill(ThemeColor.accent) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
    }
}
