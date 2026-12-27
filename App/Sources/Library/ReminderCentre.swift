import Foundation
import SubsflowCore
import UserNotifications

/// Where reminders wait until they are shown.
protocol ReminderCentre {
    /// How many can wait at once.
    var limit: Int { get }

    /// Whether the owner allows notifications. Nil if the owner hasn't been asked.
    func isAllowed() async -> Bool?

    /// Asks the owner to allow notifications. True if they do.
    func askToAllow() async -> Bool

    /// Makes these the only ones waiting.
    func replaceAll(with reminders: [Reminder]) async throws
}

/// The system's notification centre.
final class SystemReminderCentre: NSObject, ReminderCentre {
    let limit = 64
    private let centre = UNUserNotificationCenter.current()
    private let openLink: (URL) -> Void
    /// Keeps other kinds of notifications out of `replaceAll`.
    private static let prefix = "reminder/"
    private nonisolated static let linkKey = "link"

    /// - Parameter openLink: called with a Subscription's link when the owner opens its reminder.
    init(openLink: @escaping (URL) -> Void) {
        self.openLink = openLink
        super.init()
        centre.delegate = self
    }

    func isAllowed() async -> Bool? {
        switch await centre.notificationSettings().authorizationStatus {
        case .notDetermined: nil
        case .denied: false
        default: true
        }
    }

    func askToAllow() async -> Bool {
        (try? await centre.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func replaceAll(with reminders: [Reminder]) async throws {
        let requests = reminders.map(request)
        let kept = Set(requests.map(\.identifier))
        let waiting = await centre.pendingNotificationRequests().map(\.identifier)
        // First, so that the limit is never exceeded.
        centre.removePendingNotificationRequests(
            withIdentifiers: waiting.filter { $0.hasPrefix(Self.prefix) && !kept.contains($0) })
        for request in requests { try await centre.add(request) }
    }

    private func request(for reminder: Reminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.subscription.details.name
        content.body = reminder.text
        content.sound = .default
        content.userInfo = [Self.linkKey: SubscriptionLink(to: reminder.subscription.id).url.absoluteString]
        // The calendar is named because the device may use another one. Without a time zone, the reminder arrives
        // at its hour wherever the owner is.
        let time = DateComponents(
            calendar: Calendar(identifier: .gregorian), year: reminder.day.year, month: reminder.day.month,
            day: reminder.day.day, hour: Reminder.hour)
        return UNNotificationRequest(
            identifier: Self.prefix + reminder.id, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: false))
    }
}

extension SystemReminderCentre: UNUserNotificationCenterDelegate {
    // The system may call these on any thread.

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let link = response.notification.request.content.userInfo[Self.linkKey] as? String, let url = URL(string: link) {
            Task { @MainActor in openLink(url) }
        }
        completionHandler()
    }

    /// Shows a reminder even while the app is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}

extension Reminder {
    /// What the notification says below the Subscription's name.
    var text: String {
        let details = subscription.details
        let date = eventDay.shortText(today: day)
        return switch event {
        case .trialEnd:
            "The Trial ends on \(date). Unless you cancel with the provider, it continues at \(details.price.text) "
                + "(\(details.renewal.interval.text.lowercased()))."
        case .renewal: "Renews on \(date) for \(details.price.text)."
        }
    }
}

#if DEBUG
/// Stands in for the system in debug builds, which never schedule real notifications. It prints only days, because
/// the rest is personal.
final class DebugReminderCentre: ReminderCentre {
    let limit = 64
    private var answer: Bool?
    private let willAllow: Bool

    /// - Parameter permission: `allowed` or `denied`. Otherwise the owner hasn't been asked, and will allow it.
    init(permission: String?) {
        answer = permission.map { $0 == "allowed" }
        willAllow = permission != "denied"
    }

    func isAllowed() -> Bool? { answer }

    func askToAllow() -> Bool {
        answer = willAllow
        return willAllow
    }

    func replaceAll(with reminders: [Reminder]) {
        // Unlike `print`, this isn't held back when the output goes to a file.
        FileHandle.standardError.write(Data("Reminders waiting: \(reminders.map(\.day.description))\n".utf8))
    }
}
#endif
