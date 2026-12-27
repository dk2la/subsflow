import SwiftUI

struct SubscriptionDetailView: View {
    let subscription: SubscriptionItem
    /// Returns to the list in a one-column layout. Nil when the list is already visible.
    let back: (() -> Void)?
    @Environment(SampleLibrary.self) private var library
    @State private var isEditing = false

    var body: some View {
        VStack(spacing: 0) {
            TopBar(isLeading: back != nil) {
                if let back {
                    Button(action: back) { Icon(.back) }
                        .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                        .accessibilityLabel("Back")
                }
                Text(subscription.name)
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
                    details
                    charges
                }
                .padding(20)
                .frame(maxWidth: Metrics.contentMaxWidth)
                .frame(maxWidth: .infinity)
            }
        }
        .themeDialog(isPresented: isEditing) {
            EditSubscriptionDialog(subscription: subscription, save: library.update) { isEditing = false }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(subscription.name)
                .textStyle(.title, .semibold)
                .foregroundStyle(ThemeColor.foreground)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                Text(subscription.state.name)
                    .textStyle(.small, .medium)
                    .foregroundStyle(subscription.state.color)
                Text("\(subscription.price) · \(subscription.interval)")
                    .textStyle(.small)
                    .monospacedDigit()
                    .foregroundStyle(ThemeColor.mutedForeground)
            }
        }
    }

    private var details: some View {
        RowGroup(title: "Details") {
            ValueRow(label: subscription.dateLabel, value: subscription.date)
            ValueRow(label: "Category", value: subscription.category.name)
            ValueRow(label: "Mailbox", value: subscription.mailbox)
        }
    }

    private var charges: some View {
        RowGroup(title: "Charges") {
            if subscription.charges.isEmpty { ValueRow(label: "No Charges yet", value: "") }
            ForEach(subscription.charges) { charge in
                ValueRow(label: "\(charge.date) · \(charge.evidence)", value: charge.amount)
            }
        }
    }

    private var menuEntries: [MenuEntry] {
        [.item("Edit", icon: .pencil) { isEditing = true }, .separator, .label("State")]
            + SubscriptionState.allCases.map { state in
                .choice(state.name, isSelected: subscription.state == state) {
                    var changed = subscription
                    changed.state = state
                    library.update(changed)
                }
            }
    }
}
