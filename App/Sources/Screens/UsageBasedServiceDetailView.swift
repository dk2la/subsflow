import SubsflowCore
import SwiftUI

struct UsageBasedServiceDetailView: View {
    let service: UsageBasedService
    /// Returns to the list in a one-column layout. Nil when the list is already visible.
    let back: (() -> Void)?
    @Environment(Library.self) private var library
    @Environment(Workspace.self) private var workspace

    var body: some View {
        VStack(spacing: 0) {
            TopBar(isLeading: back != nil) {
                if let back {
                    Button(action: back) { Icon(.back) }
                        .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                        .accessibilityLabel("Back")
                }
                Text(service.details.name)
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
                    RowGroup(title: "Details") {
                        ValueRow(label: "Spent this month", value: library.spentThisMonth(on: [service]).spentText)
                        ValueRow(label: "Category", value: service.details.category.name)
                        ForEach(service.sources, id: \.self) { ValueRow(label: "Mailbox", value: $0.mailbox) }
                    }
                    ChargeRows(charges: library.charges.of(service.id)) { id in
                        workspace.attempt { try await library.confirmCharge(id) }
                    }
                }
                .padding(20)
                .frame(maxWidth: Metrics.contentMaxWidth)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Text(service.details.name)
                    .textStyle(.title, .semibold)
                    .foregroundStyle(ThemeColor.foreground)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button("Add Charge") { workspace.addCharge(to: service) }
                    .buttonStyle(.theme(.outline, size: .small))
                    .fixedSize()
            }
            Text("Usage-based Service")
                .textStyle(.small)
                .foregroundStyle(ThemeColor.mutedForeground)
        }
    }

    private var menuEntries: [MenuEntry] {
        [
            .item("Edit", icon: .pencil, shortcut: "E") { workspace.edit(service) },
            .item("Add Charge", icon: .plus) { workspace.addCharge(to: service) },
        ]
    }
}
