import SwiftUI

/// T3 Code's switch. The label is for accessibility only: a `SettingRow` shows it as text.
struct ThemeToggle: View {
    let label: String
    let isOn: Bool
    let set: (Bool) -> Void

    var body: some View {
        Toggle(label, isOn: Binding(get: { isOn }, set: { set($0) })).toggleStyle(Style())
    }

    private struct Style: ToggleStyle {
        @Environment(\.isCompactLayout) private var isCompact

        func makeBody(configuration: Configuration) -> some View {
            let size: CGFloat = isCompact ? 20 : 16
            Button { configuration.isOn.toggle() } label: {
                Circle()
                    .fill(configuration.isOn ? ThemeColor.background : .switchThumbOff)
                    .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
                    .frame(width: size - 2, height: size - 2)
                    .padding(2)
                    .frame(width: size * 2 - 2, alignment: configuration.isOn ? .trailing : .leading)
                    .background(configuration.isOn ? ThemeColor.primary : .input, in: Capsule())
                    .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
            .animation(.easeOut(duration: 0.15), value: configuration.isOn)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
        }
    }
}
