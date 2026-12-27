import SubsflowCore
import SwiftUI

struct UsageBasedServiceDetailView: View {
    let service: UsageBasedService
    /// Returns to the list in a one-column layout. Nil when the list is already visible.
    let back: (() -> Void)?
    @Environment(Library.self) private var library
    @State private var dialog: OpenDialog?
    @State private var problem: String?

    private enum OpenDialog { case edit, addCharge }

    private var charges: [Charge] { library.charges.of(service.id) }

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
                    ChargeRows(charges: charges, confirm: confirm)
                }
                .padding(20)
                .frame(maxWidth: Metrics.contentMaxWidth)
                .frame(maxWidth: .infinity)
            }
        }
        .themeDialog(isPresented: dialog != nil) {
            switch dialog {
            case .edit:
                UsageBasedServiceDialog(
                    editing: service, save: { try await library.edit(service.id, $0) }, close: { dialog = nil })
            case .addCharge:
                ChargeDialog(
                    serviceName: service.details.name, latest: charges.first, today: library.today,
                    save: { try await library.addCharge($0, to: service.id) }, close: { dialog = nil })
            case nil: EmptyView()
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
                Button("Add Charge") { dialog = .addCharge }
                    .buttonStyle(.theme(.outline, size: .small))
                    .fixedSize()
            }
            Text("Usage-based Service")
                .textStyle(.small)
                .foregroundStyle(ThemeColor.mutedForeground)
            if let problem { ProblemText(text: problem) }
        }
    }

    private var menuEntries: [MenuEntry] {
        [
            .item("Edit", icon: .pencil) { dialog = .edit },
            .item("Add Charge", icon: .plus) { dialog = .addCharge },
        ]
    }

    private func confirm(_ id: Charge.ID) {
        Task {
            do {
                try await library.confirmCharge(id)
                problem = nil
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
