import SwiftUI

/// The bordered text field used in dialogs.
struct ThemeTextField: View {
    let label: String
    @Binding var text: String
    /// True for the field to type in as soon as it appears.
    var startsFocused = false
    /// True for a password, which isn't shown.
    var isSecret = false
    @FocusState private var isFocused: Bool
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.large)
        Group {
            if isSecret {
                SecureField(label, text: $text, prompt: Text(""))
            } else {
                TextField(label, text: $text, prompt: Text(""))
            }
        }
            .labelsHidden()
            .accessibilityLabel(label)
            .textFieldStyle(.plain)
            .focused($isFocused)
            .textStyle(isCompact ? .base : .small)
            .foregroundStyle(ThemeColor.foreground)
            .padding(.horizontal, 12)
            .frame(minHeight: isCompact ? 36 : 32)
            .background(ThemeColor.fieldSurface, in: shape)
            .overlay {
                if isFocused { shape.strokeBorder(ThemeColor.primary.opacity(0.24), lineWidth: 4) }
                shape.strokeBorder(isFocused ? ThemeColor.primary : .input)
            }
            .contentShape(shape)
            .onTapGesture { isFocused = true }
            .task {
                guard startsFocused else { return }
                // A field can't take focus while its dialog is still being inserted.
                try? await Task.sleep(for: .milliseconds(50))
                isFocused = true
            }
    }
}

/// A label above a control.
struct LabeledField<Control: View>: View {
    let label: String
    @ViewBuilder let control: Control

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .textStyle(.small, .medium)
                .foregroundStyle(ThemeColor.foreground)
                .accessibilityHidden(true)
            control
        }
    }
}

/// A button that shows the chosen value and opens a menu of the others.
struct ThemeSelect: View {
    let label: String
    let value: String
    let entries: [MenuEntry]

    var body: some View {
        ThemeMenu(entries: entries, matchesButtonWidth: true) {
            Text(value)
            Spacer(minLength: 0)
            Icon(.chevronDown).foregroundStyle(ThemeColor.mutedForeground)
        }
        .buttonStyle(.theme(.outline, fillsWidth: true))
        .accessibilityLabel("\(label), \(value)")
    }
}

/// A muted explanation.
struct NoteText: View {
    let text: String

    var body: some View {
        Text(text)
            .textStyle(.small)
            .foregroundStyle(ThemeColor.mutedForeground)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A link to a page of a provider.
struct PageLink: View {
    let title: String
    let page: URL

    var body: some View {
        Link(title, destination: page)
            .textStyle(.small, .medium)
            .foregroundStyle(ThemeColor.primary)
    }
}

/// What is wrong with a field or a dialog.
struct ProblemText: View {
    let text: String

    var body: some View {
        Text(text)
            .textStyle(.extraSmall)
            .foregroundStyle(ThemeColor.destructive)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A titled, bordered group whose rows are separated by hairlines, like the groups in T3 Code's settings.
struct RowGroup<Rows: View>: View {
    let title: String
    @ViewBuilder let rows: Rows

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.extraLarge)
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .textStyle(.small, .medium)
                .foregroundStyle(ThemeColor.foreground)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                Group(subviews: rows) { subviews in
                    ForEach(subviews) { row in
                        if row.id != subviews.first?.id {
                            Rectangle().fill(ThemeColor.border.opacity(0.5)).frame(height: 1)
                        }
                        row
                    }
                }
            }
            .background(ThemeColor.card.opacity(0.4), in: shape)
            .overlay { shape.strokeBorder(ThemeColor.border.opacity(0.6)) }
        }
    }
}

/// One name and value inside a `RowGroup`.
struct ValueRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label)
                .textStyle(.small)
                .foregroundStyle(ThemeColor.mutedForeground)
            Spacer(minLength: 0)
            Text(value)
                .textStyle(.small, .medium)
                .foregroundStyle(ThemeColor.foreground)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
        .rowPadding()
        .accessibilityElement(children: .combine)
    }
}
