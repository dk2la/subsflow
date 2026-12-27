import SwiftUI

struct CommandItem {
    let title: String
    var icon: IconName?
    /// The colour of a dot shown in place of an icon.
    var dot: ThemeColor?
    var hotkey: Hotkey?
    var isSelected = false
    let perform: () -> Void
}

struct CommandSection {
    /// Nil if there is only one section.
    let title: String?
    let items: [CommandItem]
}

/// A searchable list, used for all actions and for the choices that some of them offer. Copied from T3 Code's command
/// palette.
struct CommandMenuDialog: View {
    let prompt: String
    let sections: [CommandSection]
    let close: () -> Void
    @State private var search = ""
    /// Counts through all matching items, from the first section to the last.
    @State private var highlighted = 0
    @State private var listHeight: CGFloat = 0
    @FocusState private var isFocused: Bool
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        VStack(spacing: 0) {
            field
            list
            footer
        }
        .onChange(of: search) { highlighted = 0 }
        .background {
            // Esc also has to work once the field has lost the keyboard.
            Button("Close", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
        }
        .task {
            // A field can't take focus while its dialog is still being inserted.
            try? await Task.sleep(for: .milliseconds(50))
            isFocused = true
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            Icon(.search).foregroundStyle(ThemeColor.mutedForeground)
            TextField(prompt, text: $search, prompt: Text(prompt).foregroundStyle(ThemeColor.mutedForeground))
                .accessibilityLabel(prompt)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .textStyle(isCompact ? .base : .small)
                .foregroundStyle(ThemeColor.foreground)
                .onKeyPress(keys: [.downArrow], phases: [.down, .repeat]) { _ in move(1) }
                .onKeyPress(keys: [.upArrow], phases: [.down, .repeat]) { _ in move(-1) }
                .onSubmit(chooseHighlighted)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
    }

    private var list: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    let matching = matching
                    if matching.isEmpty {
                        Text("Nothing found")
                            .textStyle(isCompact ? .base : .small)
                            .foregroundStyle(ThemeColor.mutedForeground)
                            .frame(maxWidth: .infinity)
                            .padding(8)
                    }
                    ForEach(matching.indices, id: \.self) { index in
                        let (section, item) = matching[index]
                        if let title = sections[section].title, index == 0 || matching[index - 1].section != section {
                            Text(title)
                                .textStyle(.extraSmall, .medium)
                                .foregroundStyle(ThemeColor.mutedForeground)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .padding(.top, index == 0 ? 0 : 6)
                                .accessibilityAddTraits(.isHeader)
                        }
                        CommandRow(item: item, isHighlighted: index == highlighted) { choose(item) }
                            .onContinuousHover { if case .active = $0 { highlighted = index } }
                            .id(index)
                    }
                }
                .padding(8)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { listHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: listHeight)
            .onChange(of: highlighted) { scroll.scrollTo(highlighted) }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            hint(["↑", "↓"], "Move")
            hint(["Enter"], "Choose")
            hint(["Esc"], "Close")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(ThemeColor.foreground.opacity(0.025))
        .overlay(alignment: .top) { Rectangle().fill(ThemeColor.keyCap).frame(height: 1) }
        .accessibilityHidden(true)
    }

    private func hint(_ keys: [String], _ text: String) -> some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { KeyCap($0) }
            Text(text).textStyle(.extraSmall, .medium).foregroundStyle(ThemeColor.mutedForeground)
        }
    }

    /// Those whose title contains every word typed, with the position of their section.
    private var matching: [(section: Int, item: CommandItem)] {
        let words = search.split(separator: " ")
        return sections.indices.flatMap { section in
            sections[section].items
                .filter { item in words.allSatisfy { item.title.localizedStandardContains($0) } }
                .map { (section, $0) }
        }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        let count = matching.count
        if count > 0 { highlighted = (highlighted + step + count) % count }
        return .handled
    }

    private func chooseHighlighted() {
        let matching = matching
        if matching.indices.contains(highlighted) { choose(matching[highlighted].item) }
    }

    /// Closes first, because the action may open another dialog.
    private func choose(_ item: CommandItem) {
        close()
        item.perform()
    }
}

private struct CommandRow: View {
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
                    RoundedRectangle(cornerRadius: Radius.large).fill(ThemeColor.foreground.opacity(0.09))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityAddTraits(item.isSelected ? .isSelected : [])
    }
}
