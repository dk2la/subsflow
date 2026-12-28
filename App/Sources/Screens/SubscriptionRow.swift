import SubsflowCore
import SwiftUI

/// One Subscription in the list.
struct SubscriptionRow: View {
    let subscription: Subscription
    /// The latest the owner hasn't seen. It takes the place of the interval and Mailbox.
    let notice: Notice?
    let today: CalendarDay
    let isCurrent: Bool
    var isFocused = false
    var isSelected = false
    var isSelecting = false
    let open: () -> Void

    var body: some View {
        let details = subscription.details
        SidebarCardRow(isCurrent: isCurrent, isFocused: isFocused, action: open) {
            Icon(isSelected ? .select : isSelecting ? .unselected : details.category.icon)
                .foregroundStyle(isSelected ? ThemeColor.primary : .sidebarMutedForeground)
            Text(details.name)
                .textStyle(.small, .medium)
                .foregroundStyle(ThemeColor.sidebarForeground)
            Spacer(minLength: 0)
            if let date {
                Text(date)
                    .textStyle(.extraSmall)
                    .monospacedDigit()
                    .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
                    .fixedSize()
            }
        } bottom: {
            StateLabel(state: subscription.state)
            if let notice {
                Text(notice.kind.shortText)
                    .textStyle(.extraSmall, .medium)
                    .foregroundStyle(ThemeColor.warning)
            } else {
                Text(details.renewal.interval.text)
                    .textStyle(.extraSmall)
                    .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
                    .layoutPriority(1)
                if !subscription.mailboxes.isEmpty {
                    Text(subscription.mailboxes.joined(separator: ", "))
                        .textStyle(.extraSmall)
                        .foregroundStyle(ThemeColor.sidebarMutedForeground)
                }
            }
            Spacer(minLength: 0)
            Text(details.price.text)
                .textStyle(.extraSmall, .medium)
                .monospacedDigit()
                .foregroundStyle(ThemeColor.sidebarForeground)
                .fixedSize()
        }
        .accessibilityValue(isSelected ? "Selected" : "")
    }

    private var date: String? {
        subscription.state.dateText(subscription.details.renewal.next, today: today)
    }
}
