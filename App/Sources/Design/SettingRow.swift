import SwiftUI

/// One setting inside a `RowGroup`: what it is and does, with its control on the right.
struct SettingRow<Control: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let control: Control
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .textStyle(.small, .medium)
                    .foregroundStyle(ThemeColor.foreground)
                Text(detail)
                    .textStyle(.extraSmall)
                    .foregroundStyle(ThemeColor.mutedForeground)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            control
        }
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.vertical, 12)
    }
}
