import SubsflowCore
import SwiftUI

/// The sidebar: totals, search, Categories, and the Subscriptions and Usage-based Services in the chosen one.
struct SubscriptionListView: View {
    /// The id of a Subscription or a Usage-based Service.
    @Binding var selection: UUID?
    @Binding var screen: Screen?
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var navigation
    @State private var query = SubscriptionQuery()
    @State private var adding: Adding?
    @State private var export: Export?
    @State private var exportProblem: String?

    private enum Adding { case subscription, usageBasedService }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(isLeading: true) {
                Text("Subsflow")
                    .textStyle(.small, .medium)
                    .kerning(-0.35)
                    .foregroundStyle(ThemeColor.sidebarForeground)
                Spacer(minLength: 0)
                Button { navigation.page = .settings } label: { Icon(.settings) }
                    .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                    .accessibilityLabel("Settings")
                ThemeMenu(entries: addEntries) { Icon(.plus) }
                    .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                    .accessibilityLabel("Add or export")
            }
            if let exportProblem {
                ProblemText(text: exportProblem)
                    .padding(.horizontal, Metrics.sidebarInset + Metrics.rowInset)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    totals
                    SidebarSearchField(prompt: "Search", text: $query.search)
                    ScreenRows(screen: $screen).padding(.top, 8)
                    categories.padding(.top, 8)
                    listHeader
                    list
                    usageBasedServices
                }
                .padding(.horizontal, Metrics.sidebarInset)
                .padding(.bottom, Metrics.sidebarInset)
            }
            .scrollIndicators(.never)
            if case .off(let reason) = library.syncStatus { SyncNotice(reason: reason) }
        }
        .background { Rectangle().fill(ThemeColor.sidebar).ignoresSafeArea() }
        .csvExporter($export, problem: $exportProblem)
        .themeDialog(isPresented: adding != nil) {
            switch adding {
            case .subscription:
                SubscriptionDialog(
                    adding: SubscriptionDraft(category: query.category ?? .entertainment, today: library.today),
                    save: { selection = try await library.add($0, state: $1) },
                    close: { adding = nil })
            case .usageBasedService:
                UsageBasedServiceDialog(
                    addingIn: query.category ?? .work, save: { selection = try await library.add($0) },
                    close: { adding = nil })
            case nil: EmptyView()
            }
        }
    }

    private var addEntries: [MenuEntry] {
        [
            .item("Add Subscription") { adding = .subscription },
            .item("Add Usage-based Service") { adding = .usageBasedService },
            .separator,
            .label("Export as CSV"),
            .item("All items…") { export = .items },
            .item("Charge history…") { export = .charges },
        ]
    }

    @ViewBuilder private var totals: some View {
        let totals = library.subscriptions.totals
        let services = library.usageBasedServices.matching()
        if !totals.isEmpty || !services.isEmpty {
            TotalsView(totals: totals, usage: services.isEmpty ? nil : library.spentThisMonth(on: services))
                .padding(.top, 4)
                .padding(.bottom, 12)
        }
    }

    private var categories: some View {
        VStack(spacing: 1) {
            SidebarNavigationRow(
                title: "All", icon: .layers, count: count(in: nil),
                isCurrent: query.category == nil
            ) { query.category = nil }
            ForEach(Category.allCases, id: \.self) { category in
                SidebarNavigationRow(
                    title: category.name, icon: category.icon, count: count(in: category),
                    isCurrent: query.category == category
                ) { query.category = category }
            }
        }
    }

    private func count(in category: Category?) -> Int {
        library.subscriptions.count(in: category) + library.usageBasedServices.count(in: category)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .textStyle(.extraSmall, .medium)
            .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
            .accessibilityAddTraits(.isHeader)
    }

    private var listHeader: some View {
        HStack(spacing: 0) {
            sectionTitle("Subscriptions")
            Spacer(minLength: 0)
            ThemeMenu(entries: [.label("Sort by")] + orderEntries) { Icon(.sort, size: 14) }
                .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                .accessibilityLabel("Sort by, \(query.order.name)")
        }
        .padding(.leading, Metrics.rowInset)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    private var orderEntries: [MenuEntry] {
        SubscriptionOrder.allCases.map { order in
            .choice(order.name, isSelected: query.order == order) { query.order = order }
        }
    }

    @ViewBuilder private var list: some View {
        let subscriptions = library.subscriptions.matching(query)
        if let problem = library.problem {
            ProblemText(text: problem).padding(.horizontal, Metrics.rowInset)
        } else if subscriptions.isEmpty {
            Text(library.subscriptions.count(in: nil) == 0 ? "No Subscriptions yet" : "No Subscriptions found")
                .textStyle(.small)
                .foregroundStyle(ThemeColor.sidebarMutedForeground)
                .padding(.horizontal, Metrics.rowInset)
                .padding(.vertical, 8)
        }
        LazyVStack(spacing: 1) {
            ForEach(subscriptions) { subscription in
                SubscriptionRow(
                    subscription: subscription, notice: library.notices(of: subscription.id).first,
                    today: library.today, isCurrent: selection == subscription.id
                ) { selection = subscription.id }
            }
        }
    }

    @ViewBuilder private var usageBasedServices: some View {
        let services = library.usageBasedServices.matching(category: query.category, search: query.search)
        if !services.isEmpty {
            sectionTitle("Usage-based Services")
                .padding(.horizontal, Metrics.rowInset)
                .padding(.top, 16)
                .padding(.bottom, 8)
            LazyVStack(spacing: 1) {
                ForEach(services) { service in
                    UsageBasedServiceRow(
                        service: service, spent: library.spentThisMonth(on: [service]),
                        isCurrent: selection == service.id
                    ) { selection = service.id }
                }
            }
        }
    }
}
