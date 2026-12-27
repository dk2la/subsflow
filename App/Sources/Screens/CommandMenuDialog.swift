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
            CommandHints()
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
