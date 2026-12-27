import SwiftUI

/// The sidebar: search, Categories, and the Subscriptions in the chosen one.
struct SubscriptionListView: View {
    @Binding var selection: SubscriptionItem.ID?
    @Environment(SampleLibrary.self) private var library
    @State private var category: CategoryItem?
    @State private var search = ""

    var body: some View {
        VStack(spacing: 0) {
            TopBar(isLeading: true) {
                Text("Subsflow")
                    .textStyle(.small, .medium)
                    .kerning(-0.35)
                    .foregroundStyle(ThemeColor.sidebarForeground)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SidebarSearchField(prompt: "Search", text: $search)
                    categories.padding(.top, 8)
                    Text(category?.name ?? "All Subscriptions")
                        .textStyle(.extraSmall, .medium)
                        .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
                        .padding(.horizontal, Metrics.rowInset)
                        .padding(.top, 16)
                        .padding(.bottom, 6)
                        .accessibilityAddTraits(.isHeader)
                    list
                }
                .padding(.horizontal, Metrics.sidebarInset)
                .padding(.bottom, Metrics.sidebarInset)
            }
            .scrollIndicators(.never)
        }
        .background { Rectangle().fill(ThemeColor.sidebar).ignoresSafeArea() }
    }

    private var categories: some View {
        VStack(spacing: 1) {
            SidebarNavigationRow(
                title: "All", icon: .layers, count: library.count(in: nil), isCurrent: category == nil
            ) { category = nil }
            ForEach(CategoryItem.allCases) { item in
                SidebarNavigationRow(
                    title: item.name, icon: item.icon, count: library.count(in: item), isCurrent: category == item
                ) { category = item }
            }
        }
    }

    @ViewBuilder private var list: some View {
        let subscriptions = library.subscriptions(in: category, matching: search)
        if subscriptions.isEmpty {
            Text("No Subscriptions found")
                .textStyle(.small)
                .foregroundStyle(ThemeColor.sidebarMutedForeground)
                .padding(.horizontal, Metrics.rowInset)
                .padding(.vertical, 8)
        }
        LazyVStack(spacing: 1) {
            ForEach(subscriptions) { subscription in
                SubscriptionRow(subscription: subscription, isCurrent: selection == subscription.id) {
                    selection = subscription.id
                }
            }
        }
    }
}

private struct SubscriptionRow: View {
    let subscription: SubscriptionItem
    let isCurrent: Bool
    let open: () -> Void

    var body: some View {
        SidebarCardRow(isCurrent: isCurrent, action: open) {
            Icon(subscription.category.icon).foregroundStyle(ThemeColor.sidebarMutedForeground)
            Text(subscription.name)
                .textStyle(.small, .medium)
                .foregroundStyle(ThemeColor.sidebarForeground)
            Spacer(minLength: 0)
            Text(subscription.shortDate)
                .textStyle(.extraSmall)
                .monospacedDigit()
                .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
                .fixedSize()
        } bottom: {
            Text(subscription.mailbox)
                .textStyle(.extraSmall)
                .truncationMode(.middle)
                .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
            Spacer(minLength: 0)
            Text(subscription.state.name)
                .textStyle(.extraSmall, .medium)
                .foregroundStyle(subscription.state.color)
                .fixedSize()
        }
    }
}
