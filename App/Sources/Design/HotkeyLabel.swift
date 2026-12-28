import SwiftUI

/// A hotkey as T3 Code draws one, with a cap for each key.
struct HotkeyLabel: View {
    let hotkey: Hotkey

    var body: some View {
        HStack(spacing: 4) {
            if let prefix = hotkey.prefix {
                KeyCap(String(prefix).uppercased())
                Text("then").textStyle(.extraSmall).foregroundStyle(ThemeColor.mutedForeground)
            }
            ForEach(hotkey.keyLabels, id: \.self) { KeyCap($0) }
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

struct KeyCap: View {
    private let label: String

    init(_ label: String) { self.label = label }

    var body: some View {
        Text(label)
            .textStyle(.extraSmall, .medium)
            .foregroundStyle(ThemeColor.mutedForeground)
            .padding(.horizontal, 4)
            .frame(minWidth: 20, minHeight: 20)
            .background(ThemeColor.keyCap, in: RoundedRectangle(cornerRadius: Radius.small))
    }
}
