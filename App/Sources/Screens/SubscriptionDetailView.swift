import SubsflowCore
import SwiftUI

struct SubscriptionDetailView: View {
    let subscription: Subscription
    /// Returns to the list in a one-column layout. Nil when the list is already visible.
    let back: (() -> Void)?
    @Environment(Library.self) private var library
    @Environment(\.openURL) private var openURL
    @State private var dialog: OpenDialog?
    @State private var problem: String?

    private enum OpenDialog { case edit, cancelled }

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
                    NoticeRows(notices: library.notices(of: subscription.id)) { id in
                        attempt { try await library.markSeen(id) }
                    }
                    detailRows
                    SubscriptionReminderRows(subscription: subscription) { timing in
                        attempt { try await library.setReminder(of: subscription.id, to: timing) }
                    }
                    ChargeRows(charges: library.charges.of(subscription.id)) { id in
                        attempt { try await library.confirmCharge(id) }
                    }
                }
                .padding(20)
                .frame(maxWidth: Metrics.contentMaxWidth)
                .frame(maxWidth: .infinity)
            }
        }
        .themeDialog(isPresented: dialog != nil) {
            switch dialog {
            case .edit:
                SubscriptionDialog(
                    editing: subscription, today: library.today,
                    save: { try await library.edit(subscription.id, $0) }, close: { dialog = nil })
            case .cancelled:
                CancelledDialog(
                    subscription: subscription, record: { change(to: .cancelled) }, close: { dialog = nil })
            case nil: EmptyView()
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(details.name)
                .textStyle(.title, .semibold)
                .foregroundStyle(ThemeColor.foreground)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 12) {
                StateLabel(state: subscription.state, size: .small)
                Text(price)
                    .textStyle(.small)
                    .monospacedDigit()
                    .foregroundStyle(ThemeColor.mutedForeground)
            }
            if subscription.state == .cancelled {
                Text("You recorded that you cancelled with the provider. Subsflow didn't cancel anything itself.")
                    .textStyle(.small)
                    .foregroundStyle(ThemeColor.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let problem { ProblemText(text: problem) }
        }
    }

    private var detailRows: some View {
        RowGroup(title: "Details") {
            if let label = subscription.state.dateLabel {
                ValueRow(label: label, value: details.renewal.next.text)
            }
            ValueRow(label: "Category", value: details.category.name)
            if let page = details.cancellationPage {
                CancellationLinkRow(page: page) { openURL(page.url) }
            }
            ForEach(subscription.sources, id: \.self) { ValueRow(label: "Mailbox", value: $0.mailbox) }
        }
    }

    private var menuEntries: [MenuEntry] {
        [.item("Edit", icon: .pencil) { dialog = .edit }]
            + (details.cancellationPage.map { page in
                [.item("Open cancellation page", icon: .externalLink) { openURL(page.url) }]
            } ?? [])
            + [.separator, .label("Change state")]
            + subscription.state.changes.map { state in
                .item("Mark as \(state.name)\(state == .cancelled ? "…" : "")") {
                    if state == .cancelled { dialog = .cancelled } else { change(to: state) }
                }
            }
    }

    private var price: String {
        let price = "\(details.price.text) · \(details.renewal.interval.text)"
        return subscription.state == .trial ? "then \(price)" : price
    }

    private func change(to state: SubscriptionState) {
        attempt { try await library.changeState(of: subscription.id, to: state) }
    }

    private func attempt(_ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
                problem = nil
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
