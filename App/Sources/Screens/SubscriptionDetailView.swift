import SubsflowCore
import SwiftUI

struct SubscriptionDetailView: View {
    let subscription: Subscription
    /// Returns to the list in a one-column layout. Nil when the list is already visible.
    let back: (() -> Void)?
    @Environment(Library.self) private var library
    @State private var isEditing = false

    private var details: SubscriptionDetails { subscription.details }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(isLeading: back != nil) {
                if let back {
                    Button(action: back) { Icon(.back) }
                        .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                        .accessibilityLabel("Back")
                }
                Text(details.name)
                    .textStyle(.small, .medium)
                    .foregroundStyle(ThemeColor.foreground)
                    .lineLimit(1)
                Spacer(minLength: 0)
                ThemeMenu(entries: menuEntries) { Icon(.more) }
                    .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                    .accessibilityLabel("More actions")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    summary
                    detailRows
                }
                .padding(20)
                .frame(maxWidth: Metrics.contentMaxWidth)
                .frame(maxWidth: .infinity)
            }
        }
        .themeDialog(isPresented: isEditing) {
            SubscriptionDialog(
                editing: details, save: { try await library.edit(subscription.id, $0) },
                close: { isEditing = false })
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(details.name)
                .textStyle(.title, .semibold)
                .foregroundStyle(ThemeColor.foreground)
                .accessibilityAddTraits(.isHeader)
            Text("\(details.price.text) · \(details.renewal.interval.text)")
                .textStyle(.small)
                .monospacedDigit()
                .foregroundStyle(ThemeColor.mutedForeground)
        }
    }

    private var detailRows: some View {
        RowGroup(title: "Details") {
            ValueRow(label: "Next renewal", value: details.renewal.next.text)
            ValueRow(label: "Category", value: details.category.name)
        }
    }

    private var menuEntries: [MenuEntry] {
        [.item("Edit", icon: .pencil) { isEditing = true }]
    }
}
