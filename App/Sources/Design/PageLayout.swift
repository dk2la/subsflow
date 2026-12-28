import SwiftUI

/// What fills the main area: a top bar with the page's name, and content that scrolls below it.
struct PageLayout<Actions: View, Content: View>: View {
    let title: String
    /// Whether the name in the top bar is the page's heading. Otherwise the content has one.
    var isHeading = true
    /// Returns to the list in a one-column layout. Nil when the list is already visible.
    let back: (() -> Void)?
    @ViewBuilder let actions: Actions
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            TopBar(isLeading: back != nil) {
                if let back {
                    Button(action: back) { Icon(.back) }
                        .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                        .accessibilityLabel("Back")
                }
                Text(title)
                    .textStyle(.small, .medium)
                    .foregroundStyle(ThemeColor.foreground)
                    .lineLimit(1)
                    .accessibilityAddTraits(isHeading ? .isHeader : [])
                Spacer(minLength: 0)
                actions
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) { content }
                    .padding(20)
                    .frame(maxWidth: Metrics.contentMaxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}
