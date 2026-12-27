import SwiftUI

/// The settings for this device's reminders.
struct ReminderSettings: View {
    @Environment(Library.self) private var library
    @Environment(Reminders.self) private var reminders

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RowGroup(title: "Reminders") {
                SettingRow(
                    title: "Reminders on this \(deviceName)",
                    detail: "2 days before a Trial ends and 7 days before a yearly renewal. "
                        + "You can change this for each Subscription."
                ) {
                    ThemeToggle(label: "Reminders on this \(deviceName)", isOn: reminders.isOn) { isOn in
                        Task {
                            await reminders.turn(on: isOn)
                            await library.reload()
                        }
                    }
                }
            }
            if reminders.isOn { ReminderProblem() }
        }
    }
}

/// Why this device's reminders won't arrive although they are on. Shows nothing if they will.
struct ReminderProblem: View {
    @Environment(Reminders.self) private var reminders
    @Environment(\.openURL) private var openURL

    var body: some View {
        if reminders.isAllowed == false {
            HStack(spacing: 12) {
                ProblemText(text: "Notifications aren't allowed for Subsflow, so reminders can't be shown.")
                Spacer(minLength: 0)
                Button("Open Settings") { openURL(notificationSettings) }
                    .buttonStyle(.theme(.outline, size: .small))
            }
        } else if let problem = reminders.problem {
            ProblemText(text: "Reminders couldn't be updated. \(problem)")
        }
    }
}

#if os(macOS)
let deviceName = "Mac"
private let notificationSettings = URL(
    string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!
#else
let deviceName = "iPhone"
private let notificationSettings = URL(string: UIApplication.openNotificationSettingsURLString)!
#endif
