import SwiftUI

/// The background T3 Code gives every sidebar row: hover, pressed, and current.
struct SidebarRowStyle: ButtonStyle {
    var isCurrent = false
    /// Whether the keyboard is on this row.
    var isFocused = false
    var cornerRadius = Radius.medium

    func makeBody(configuration: Configuration) -> some View {
        StyledRow(style: self, configuration: configuration)
    }

    private struct StyledRow: View {
        let style: SidebarRowStyle
        let configuration: Configuration
        @State private var isHovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: style.cornerRadius)
            configuration.label
                .background {
                    if style.isCurrent || configuration.isPressed {
                        shape.fill(ThemeColor.rowActive)
                            .overlay { shape.strokeBorder(ThemeColor.rowRing) }
                    } else if isHovering {
                        shape.fill(ThemeColor.rowHover)
                    }
                }
                .overlay { if style.isFocused { shape.strokeBorder(ThemeColor.primary.opacity(0.7)) } }
                .contentShape(shape)
                .onHover { isHovering = $0 }
        }
    }
}

/// A one-line sidebar row with an icon and a trailing count. T3 Code uses it for projects.
struct SidebarNavigationRow: View {
    let title: String
    let icon: IconName
    let count: Int
    let isCurrent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Icon(icon).foregroundStyle(ThemeColor.sidebarMutedForeground)
                Text(title)
                    .textStyle(.small, .medium)
                    .foregroundStyle(ThemeColor.sidebarForeground.opacity(0.9))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(count, format: .number)
                    .textStyle(.extraSmall)
                    .monospacedDigit()
                    .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
            }
            .padding(.horizontal, Metrics.rowInset)
            .frame(minHeight: 32)
        }
        .buttonStyle(SidebarRowStyle(isCurrent: isCurrent, cornerRadius: Radius.large))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// The two-line row T3 Code uses for threads: 8 px padding and two 20 px lines, 4 px apart.
struct SidebarCardRow<Top: View, Bottom: View>: View {
    let isCurrent: Bool
    var isFocused = false
    let action: () -> Void
    @ViewBuilder let top: Top
    @ViewBuilder let bottom: Bottom

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                HStack(spacing: 6) { top }.frame(minHeight: 20)
                HStack(spacing: 6) { bottom }.frame(minHeight: 20)
            }
            .lineLimit(1)
            .padding(.horizontal, Metrics.rowInset)
            .padding(.vertical, Metrics.sidebarInset)
        }
        .buttonStyle(SidebarRowStyle(isCurrent: isCurrent, isFocused: isFocused))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
    }
}

/// The search field that sits among the sidebar rows.
struct SidebarSearchField: View {
    let prompt: String
    @Binding var text: String
    /// The field takes the keyboard each time this changes.
    var focusRequest = 0
    /// Called on Enter, once the field has given the keyboard back.
    var submit: () -> Void = {}
    @FocusState private var isFocused: Bool
    @State private var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.medium)
        HStack(spacing: 8) {
            Icon(.search)
            TextField(
                prompt, text: $text,
                prompt: Text(prompt).foregroundStyle(ThemeColor.sidebarMutedForeground)
            )
            .accessibilityLabel(prompt)
            .textFieldStyle(.plain)
            .focused($isFocused)
            .textStyle(.small, .medium)
            .onSubmit {
                // On the Mac the field takes the keyboard back right after this.
                Task {
                    endTextEditing()
                    submit()
                }
            }
            .onKeyPress(.escape) {
                text = ""
                isFocused = false
                return .handled
            }
        }
        .onChange(of: focusRequest) { isFocused = true }
        .foregroundStyle(isFocused ? ThemeColor.sidebarForeground : .sidebarMutedForeground)
        .padding(.horizontal, 8)
        .frame(minHeight: 32)
        .background { if isFocused || isHovering { shape.fill(ThemeColor.rowHover) } }
        .overlay { if isFocused { shape.strokeBorder(ThemeColor.primary.opacity(0.7)) } }
        .contentShape(shape)
        .onTapGesture { isFocused = true }
        .onHover { isHovering = $0 }
    }
}
