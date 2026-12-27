import Foundation

extension Subsflow {
    /// The reminders still to come, soonest first: the next one of every Subscription, and any others within
    /// twelve months, because the app may not be opened in between.
    /// - Parameter limit: how many to return at most. iOS keeps no more than 64 waiting for an app.
    public func reminders(limit: Int = 64) async throws -> [Reminder] {
        let (now, timeZone) = (now(), timeZone())
        let today = CalendarDay(now, in: timeZone)
        let end = today.adding(months: 12, dayOfMonth: today.day)
        let reminders = try await reconciled().subscriptions
            .flatMap { $0.subscription.upcomingReminders(after: now, in: timeZone, until: end) }
            .sorted { ($0.day, $0.eventDay, $0.id) < ($1.day, $1.eventDay, $1.id) }
        return Array(reminders.prefix(limit))
    }

    /// Records when the owner wants to be reminded of a Subscription's next date, and of later ones of its kind.
    /// Turning reminders off applies to the whole Subscription.
    public func setReminder(of id: Subscription.ID, to timing: ReminderTiming) async throws {
        let change = try await update(id) { subscription, _ in subscription.setReminder(timing) }
        await record(.changedReminder, [change])
    }
}
