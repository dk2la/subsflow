import SwiftUI

/// The bordered text field used in dialogs.
struct ThemeTextField: View {
    let label: String
    @Binding var text: String
    @FocusState private var isFocused: Bool
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.large)
        TextField(label, text: $text, prompt: Text(""))
            .labelsHidden()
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
    @Environment(\.isCompactLayout) private var isCompact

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
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
