import SubsflowCore
import SwiftUI

/// One Subscription in the list.
struct SubscriptionRow: View {
    let subscription: Subscription
    /// The latest the owner hasn't seen. It takes the place of the Mailbox.
    let notice: Notice?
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
            if let date {
                Text(date)
                    .textStyle(.extraSmall)
                    .monospacedDigit()
                    .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
                    .fixedSize()
            }
        } bottom: {
            StateLabel(state: subscription.state)
            Text(details.renewal.interval.text)
                .textStyle(.extraSmall)
                .foregroundStyle(ThemeColor.sidebarSecondaryLabel)
                .layoutPriority(1)
            if let notice {
                Text(notice.kind.shortText)
                    .textStyle(.extraSmall, .medium)
                    .foregroundStyle(ThemeColor.warning)
            } else if let source = subscription.source {
                Text(source.mailbox)
                    .textStyle(.extraSmall)
                    .foregroundStyle(ThemeColor.sidebarMutedForeground)
            }
            Spacer(minLength: 0)
            Text(details.price.text)
                .textStyle(.extraSmall, .medium)
                .monospacedDigit()
                .foregroundStyle(ThemeColor.sidebarForeground)
                .fixedSize()
        }
    }

    private var date: String? {
        let day = subscription.details.renewal.next.shortText(today: today)
        return switch subscription.state {
        case .trial: "ends \(day)"
        case .active: day
        case .cancelled: "until \(day)"
        case .ended: nil
        }
    }
}
