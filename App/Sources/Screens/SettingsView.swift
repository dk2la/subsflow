import SwiftUI

/// The app's settings. Each group is a view of its own, listed in `body`.
struct SettingsView: View {
    /// Returns to the list in a one-column layout. Nil when the list is already visible.
    let back: (() -> Void)?

    var body: some View {
        PageLayout(title: "Settings", back: back) {
        } content: {
            ReadingSettingsGroup()
            ReminderSettings()
            ComposioSettings()
        }
    }
}
