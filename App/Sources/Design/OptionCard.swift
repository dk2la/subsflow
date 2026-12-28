import SwiftUI

/// One of a few choices that need explaining.
struct OptionCard: View {
    let title: String
    /// What matters most about it.
    let detail: String
    let explanation: String
    let isSelected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) { card }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.large)
        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .textStyle(.small, .medium)
                    .foregroundStyle(ThemeColor.foreground)
                Text(detail)
                    .textStyle(.extraSmall, .medium)
                    .foregroundStyle(ThemeColor.foreground)
                Text(explanation)
                    .textStyle(.extraSmall)
                    .foregroundStyle(ThemeColor.mutedForeground)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Icon(.check)
                .foregroundStyle(ThemeColor.primary)
                .opacity(isSelected ? 1 : 0)
        }
        .padding(12)
        .background(ThemeColor.fieldSurface, in: shape)
        .overlay { shape.strokeBorder(isSelected ? ThemeColor.primary : .input) }
        .contentShape(shape)
    }
}
