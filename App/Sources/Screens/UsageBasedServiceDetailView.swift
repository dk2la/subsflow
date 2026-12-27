import SubsflowCore
import SwiftUI

struct UsageBasedServiceDetailView: View {
    let service: UsageBasedService
    /// Returns to the list in a one-column layout. Nil when the list is already visible.
    let back: (() -> Void)?
    @Environment(Library.self) private var library
    @Environment(Workspace.self) private var workspace

    var body: some View {
        PageLayout(title: service.details.name, isHeading: false, back: back) {
            ThemeMenu(entries: menuEntries) { Icon(.more) }
                .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                .accessibilityLabel("More actions")
        } content: {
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
