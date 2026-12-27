import SubsflowCore
import SwiftUI

/// When the owner is reminded of one Subscription. Shows nothing for one that no longer renews.
struct SubscriptionReminderRows: View {
    let subscription: Subscription
    let choose: (ReminderTiming) -> Void
    @Environment(Library.self) private var library
    @Environment(Reminders.self) private var reminders
    @Environment(Navigation.self) private var navigation

    var body: some View {
        if let event = subscription.reminderEvent {
            VStack(alignment: .leading, spacing: 8) {
                RowGroup(title: "Reminder") {
                    SettingRow(title: event == .trialEnd ? "Before the Trial ends" : "Before it renews", detail: detail) {
                        ThemeSelect(label: "Reminder", value: value, entries: entries).frame(width: 176)
                    }
                }
                if subscription.reminderDays != nil {
                    if reminders.isOn {
                        ReminderProblem()
                    } else {
                        HStack(spacing: 12) {
                            Text("Reminders are off on this \(deviceName).")
                                .textStyle(.extraSmall)
                                .foregroundStyle(ThemeColor.mutedForeground)
                            Spacer(minLength: 0)
                            Button("Settings") { navigation.page = .settings }
                                .buttonStyle(.theme(.outline, size: .small))
                        }
                    }
                }
            }
        }
    }

    private var detail: String {
        if subscription.reminderDays == nil {
            return subscription.reminderTiming == .off
                ? "This Subscription has no reminders."
                : "Only yearly renewals have a reminder by default."
        }
        // Its own next date may be too close for a reminder. Then this is about a later one.
        let next = reminders.upcoming.first { $0.subscription.id == subscription.id }
        return next.map { "Next on \($0.day.shortText(today: library.today))." } ?? "No reminder is coming up."
    }

    private var value: String { subscription.reminderDays.map(Self.text) ?? "Off" }

    private var entries: [MenuEntry] {
        let standard = subscription.standardReminderDays
        let chosen = subscription.reminderDays
        let offered = Set([1, 2, 3, 5, 7, 14, 30] + [chosen].compactMap(\.self)).sorted()
        return offered.map { days in
            .choice(Self.text(days) + (days == standard ? " (default)" : ""), isSelected: days == chosen) {
                choose(days == standard ? .standard : .daysBefore(days))
            }
        } + [.separator, .choice("Off", isSelected: chosen == nil) { choose(.off) }]
    }

    private static func text(_ days: Int) -> String { days == 1 ? "1 day before" : "\(days) days before" }
}
