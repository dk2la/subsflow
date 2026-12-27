import SubsflowCore
import SwiftUI

/// The sidebar: totals, search, Categories, and the Subscriptions and Usage-based Services in the chosen one.
struct SubscriptionListView: View {
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var navigation
    @Environment(Workspace.self) private var workspace
    @State private var exportProblem: String?

    private var query: SubscriptionQuery { workspace.query }

    var body: some View {
        @Bindable var workspace = workspace
        @Bindable var navigation = navigation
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
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        totals
                        SidebarSearchField(
                            prompt: "Search", text: $workspace.query.search, focusRequest: workspace.searchRequest
                        ) { workspace.focusFirst() }
                        .id(searchField)
                        ScreenRows(screen: $navigation.screen).padding(.top, 8)
                        categories.padding(.top, 8)
                        listHeader
                        list
                        usageBasedServices
                    }
                    .padding(.horizontal, Metrics.sidebarInset)
                    .padding(.bottom, Metrics.sidebarInset)
                }
                .scrollIndicators(.never)
                .onChange(of: workspace.highlighted) { _, highlighted in
                    if let highlighted { scroll.scrollTo(highlighted) }
                }
                .onChange(of: workspace.peeked) { _, peeked in
                    // In one column the preview covers the lower part of the list.
                    if let peeked, workspace.isOneColumn { scroll.scrollTo(peeked, anchor: .top) }
                }
                .onChange(of: workspace.searchRequest) { scroll.scrollTo(searchField) }
            }
            if case .off(let reason) = library.syncStatus { SyncNotice(reason: reason) }
        }
        .background { Rectangle().fill(ThemeColor.sidebar).ignoresSafeArea() }
        .onChange(of: workspace.rows) { workspace.forgetHiddenRows() }
        .csvExporter($workspace.export, problem: $exportProblem)
    }

    private let searchField = "search"

    private var addEntries: [MenuEntry] {
        [
            .item("Add Subscription", shortcut: "C") { workspace.addSubscription() },
            .item("Add Usage-based Service") { workspace.addUsageBasedService() },
            .separator,
            .label("Export as CSV"),
            .item("All items…") { workspace.export = .items },
            .item("Charge history…") { workspace.export = .charges },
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
            ) { workspace.query.category = nil }
            ForEach(Category.allCases, id: \.self) { category in
                SidebarNavigationRow(
                    title: category.name, icon: category.icon, count: count(in: category),
                    isCurrent: query.category == category
                ) { workspace.query.category = category }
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
            if workspace.selected.isEmpty, !workspace.isSelecting {
                sectionTitle("Subscriptions")
                Spacer(minLength: 0)
                Button { workspace.startSelecting() } label: { Icon(.select, size: 14) }
                    .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                    .disabled(workspace.visibleSubscriptions.isEmpty)
                    .accessibilityLabel("Select Subscriptions")
                ThemeMenu(entries: [.label("Sort by")] + orderEntries) { Icon(.sort, size: 14) }
                    .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                    .accessibilityLabel("Sort by, \(query.order.name)")
            } else {
                SelectionHeader()
            }
        }
        .padding(.leading, Metrics.rowInset)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    private var orderEntries: [MenuEntry] {
        SubscriptionOrder.allCases.map { order in
            .choice(order.name, isSelected: query.order == order) { workspace.query.order = order }
        }
    }

    @ViewBuilder private var list: some View {
        let subscriptions = workspace.visibleSubscriptions
        let selected = Set(workspace.selected.map(\.id))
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
                    today: library.today, isCurrent: workspace.opened == subscription.id,
                    isFocused: workspace.highlighted == subscription.id,
                    isSelected: selected.contains(subscription.id), isSelecting: workspace.isSelecting
                ) { workspace.choose(subscription.id) }
            }
        }
    }

    @ViewBuilder private var usageBasedServices: some View {
        let services = workspace.visibleServices
        if !services.isEmpty {
            sectionTitle("Usage-based Services")
                .padding(.horizontal, Metrics.rowInset)
                .padding(.top, 16)
                .padding(.bottom, 8)
            LazyVStack(spacing: 1) {
                ForEach(services) { service in
                    UsageBasedServiceRow(
                        service: service, spent: library.spentThisMonth(on: [service]),
                        isCurrent: workspace.opened == service.id,
                        isFocused: workspace.highlighted == service.id
                    ) { workspace.open(service.id) }
                }
            }
        }
    }
}
