import SubsflowCore
import SwiftUI

/// The sidebar: search, Categories, and the Subscriptions in the chosen one.
struct SubscriptionListView: View {
    @Binding var selection: Subscription.ID?
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var navigation
    @State private var query = SubscriptionQuery()
    @State private var isAdding = false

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
                Button { isAdding = true } label: { Icon(.plus) }
                    .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                    .accessibilityLabel("Add Subscription")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SidebarSearchField(prompt: "Search", text: $query.search)
                    categories.padding(.top, 8)
                    listHeader
                    list
                }
                .padding(.horizontal, Metrics.sidebarInset)
                .padding(.bottom, Metrics.sidebarInset)
            }
            .scrollIndicators(.never)
        }
        .background { Rectangle().fill(ThemeColor.sidebar).ignoresSafeArea() }
        .themeDialog(isPresented: isAdding) {
            SubscriptionDialog(
                adding: SubscriptionDraft(category: query.category ?? .entertainment, today: library.today),
                save: { selection = try await library.add($0, state: $1) },
                close: { isAdding = false })
        }
    }

    private var categories: some View {
        VStack(spacing: 1) {
            SidebarNavigationRow(
                title: "All", icon: .layers, count: library.subscriptions.count(in: nil),
                isCurrent: query.category == nil
            ) { query.category = nil }
            ForEach(Category.allCases, id: \.self) { category in
                SidebarNavigationRow(
                    title: category.name, icon: category.icon, count: library.subscriptions.count(in: category),
                    isCurrent: query.category == category
                ) { query.category = category }
            }
        }
    }

    private var listHeader: some View {
        HStack(spacing: 0) {
            Text(query.category?.name ?? "All Subscriptions")
                .textStyle(.extraSmall, .medium)
                .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
                .accessibilityAddTraits(.isHeader)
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
                    subscription: subscription, today: library.today, isCurrent: selection == subscription.id
                ) { selection = subscription.id }
            }
        }
    }
}
