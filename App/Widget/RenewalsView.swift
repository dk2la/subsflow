import SubsflowCore
import SwiftUI
import WidgetKit

/// What the widget shows, without its background.
struct RenewalsView: View {
    let content: RenewalsEntry.Content
    let family: WidgetFamily

    var body: some View {
        switch content {
        case .renewals(let upcoming):
            if let next = upcoming.renewals.first {
                if family == .systemSmall {
                    NextRenewal(renewal: next, today: upcoming.day)
                } else {
                    RenewalRows(upcoming: upcoming, hasTitle: family != .systemMedium)
                }
            } else {
                Message(title: "Nothing renews", text: "Trials and Active Subscriptions show up here.")
            }
        case .waitingForApp:
            Message(title: "Open Subsflow", text: "Your next renewals then show up here.")
        case .notSetUp:
            Message(title: "Not set up", text: "This copy of the app can't share data with its widgets.")
        }
    }
}

/// The small widget has one Subscription, because the system gives it only one link.
private struct NextRenewal: View {
    let renewal: UpcomingRenewal
    let today: CalendarDay

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Icon(renewal.category.icon).foregroundStyle(ThemeColor.mutedForeground)
            Spacer(minLength: 4)
            Text(renewal.name)
                .textStyle(.small, .medium)
                .lineLimit(2)
            Text(renewal.price.text)
                .textStyle(.title, .semibold)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            RenewalDate(renewal: renewal, today: today)
        }
        .foregroundStyle(ThemeColor.foreground)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .widgetURL(SubscriptionLink(to: renewal.id).url)
    }
}

/// As many of the next renewals as there is room for, each with its own link.
private struct RenewalRows: View {
    let upcoming: UpcomingRenewals
    let hasTitle: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if hasTitle {
                Text("Next renewals")
                    .textStyle(.extraSmall, .medium)
                    .foregroundStyle(ThemeColor.mutedForeground)
            }
            ViewThatFits(in: .vertical) {
                ForEach((1...upcoming.renewals.count).reversed(), id: \.self) { rows(count: $0) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func rows(count: Int) -> some View {
        VStack(spacing: 6) {
            ForEach(upcoming.renewals.prefix(count)) { renewal in
                Link(destination: SubscriptionLink(to: renewal.id).url) { row(renewal) }
            }
        }
    }

    private func row(_ renewal: UpcomingRenewal) -> some View {
        HStack(spacing: 10) {
            Icon(renewal.category.icon).foregroundStyle(ThemeColor.mutedForeground)
            VStack(alignment: .leading, spacing: 0) {
                Text(renewal.name).textStyle(.small, .medium)
                RenewalDate(renewal: renewal, today: upcoming.day)
            }
            Spacer(minLength: 0)
            Text(renewal.price.text)
                .textStyle(.small, .medium)
                .monospacedDigit()
                .fixedSize()
        }
        .lineLimit(1)
        .foregroundStyle(ThemeColor.foreground)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct RenewalDate: View {
    let renewal: UpcomingRenewal
    let today: CalendarDay

    var body: some View {
        if let date = renewal.state.dateText(renewal.day, today: today) {
            Text(renewal.state == .trial ? "Trial \(date)" : date)
                .textStyle(.extraSmall)
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(renewal.state == .trial ? ThemeColor.info : .mutedForeground)
        }
    }
}

private struct Message: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .textStyle(.small, .medium)
                .foregroundStyle(ThemeColor.foreground)
            Text(text)
                .textStyle(.extraSmall)
                .foregroundStyle(ThemeColor.mutedForeground)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}
