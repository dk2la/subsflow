import SwiftUI

/// The app's settings. Each group is a view of its own, listed in `body`.
struct SettingsView: View {
    /// Returns to the list in a one-column layout. Nil when the list is already visible.
    let back: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            TopBar(isLeading: back != nil) {
                if let back {
                    Button(action: back) { Icon(.back) }
                        .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                        .accessibilityLabel("Back")
                }
                Text("Settings")
                    .textStyle(.small, .medium)
                    .foregroundStyle(ThemeColor.foreground)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ReadingSettingsGroup()
                    ReminderSettings()
                    ComposioSettings()
                }
                .padding(20)
                .frame(maxWidth: Metrics.contentMaxWidth)
                .frame(maxWidth: .infinity)
            }
        }
    }
}
