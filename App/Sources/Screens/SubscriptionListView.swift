import SubsflowCore
import SwiftUI

/// The sidebar: search, Categories, and the Subscriptions in the chosen one.
struct SubscriptionListView: View {
    @Environment(Library.self) private var library
    @Environment(Workspace.self) private var workspace

    private var query: SubscriptionQuery { workspace.query }

    var body: some View {
        @Bindable var workspace = workspace
        VStack(spacing: 0) {
            TopBar(isLeading: true) {
                Text("Subsflow")
                    .textStyle(.small, .medium)
                    .kerning(-0.35)
                    .foregroundStyle(ThemeColor.sidebarForeground)
                Spacer(minLength: 0)
                Button { workspace.addSubscription() } label: { Icon(.plus) }
                    .buttonStyle(.theme(.ghostMuted, size: .iconSmall))
                    .accessibilityLabel("Add Subscription")
            }
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        SidebarSearchField(
                            prompt: "Search", text: $workspace.query.search, focusRequest: workspace.searchRequest
                        ) { workspace.move(by: 1) }
                        categories.padding(.top, 8)
                        listHeader
                        list
                    }
                    .padding(.horizontal, Metrics.sidebarInset)
                    .padding(.bottom, Metrics.sidebarInset)
                }
                .scrollIndicators(.never)
                .onChange(of: workspace.focused) { _, focused in
                    if let focused, workspace.showsFocus { scroll.scrollTo(focused) }
                }
                .onChange(of: workspace.peeked?.id) { _, peeked in
                    // In one column the preview covers the lower part of the list.
                    if let peeked, workspace.isOneColumn { scroll.scrollTo(peeked, anchor: .top) }
                }
            }
        }
        .background { Rectangle().fill(ThemeColor.sidebar).ignoresSafeArea() }
        .onChange(of: workspace.visible.map(\.id)) { workspace.forgetHiddenRows() }
    }

    private var categories: some View {
        VStack(spacing: 1) {
            SidebarNavigationRow(
                title: "All", icon: .layers, count: library.subscriptions.count(in: nil),
                isCurrent: query.category == nil
            ) { workspace.query.category = nil }
            ForEach(Category.allCases, id: \.self) { category in
                SidebarNavigationRow(
                    title: category.name, icon: category.icon, count: library.subscriptions.count(in: category),
                    isCurrent: query.category == category
                ) { workspace.query.category = category }
            }
        }
    }

    private var listHeader: some View {
        Group {
            if workspace.selected.isEmpty { title } else { SelectionHeader() }
        }
        .padding(.leading, Metrics.rowInset)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    private var title: some View {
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
    }

    private var orderEntries: [MenuEntry] {
        SubscriptionOrder.allCases.map { order in
            .choice(order.name, isSelected: query.order == order) { workspace.query.order = order }
        }
    }

    @ViewBuilder private var list: some View {
        let subscriptions = workspace.visible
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
                    subscription: subscription, today: library.today, isCurrent: workspace.opened == subscription.id,
                    isFocused: workspace.showsFocus && workspace.focused == subscription.id,
                    isSelected: selected.contains(subscription.id)
                ) { workspace.open(subscription.id) }
            }
        }
    }
}
