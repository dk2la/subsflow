import SubsflowCore
import SwiftUI

/// One Subscription in the list.
struct SubscriptionRow: View {
    let subscription: Subscription
    let today: CalendarDay
    let isCurrent: Bool
    let open: () -> Void

    var body: some View {
        let details = subscription.details
        SidebarCardRow(isCurrent: isCurrent, action: open) {
            Icon(details.category.icon).foregroundStyle(ThemeColor.sidebarMutedForeground)
            Text(details.name)
                .textStyle(.small, .medium)
                .foregroundStyle(ThemeColor.sidebarForeground)
            Spacer(minLength: 0)
            Text(details.renewal.next.shortText(today: today))
                .textStyle(.extraSmall)
                .monospacedDigit()
                .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
                .fixedSize()
        } bottom: {
            Text(details.renewal.interval.text)
                .textStyle(.extraSmall)
                .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
            Spacer(minLength: 0)
            Text(details.price.text)
                .textStyle(.extraSmall, .medium)
                .monospacedDigit()
                .foregroundStyle(ThemeColor.sidebarForeground)
                .fixedSize()
        }
    }
}
