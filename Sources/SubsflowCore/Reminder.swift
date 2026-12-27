import Foundation

/// One message to the owner before a Trial ends or a Subscription renews.
public struct Reminder: Hashable, Sendable, Identifiable {
    public enum Event: Hashable, Sendable {
        case trialEnd
        case renewal
    }

    /// The hour at which every reminder arrives, wherever the owner is.
    public static let hour = 9

    /// The Subscription as it will stand on `day`.
    public let subscription: Subscription
    public let event: Event
    /// The day the reminder arrives, at `hour`.
    public let day: CalendarDay

    /// The day the Trial ends or the Subscription renews.
    public var eventDay: CalendarDay { subscription.details.renewal.next }

    /// The same on every device and each time it is worked out, so a reminder can replace its earlier self.
    public var id: String { "\(subscription.id.uuidString)/\(eventDay)" }
}

/// When the owner wants to be reminded.
public enum ReminderTiming: Hashable, Sendable {
    /// 2 days before a Trial ends and 7 days before a yearly renewal. No reminder for more frequent renewals.
    case standard
    /// One or more days before.
    case daysBefore(Int)
    case off
}

/// What the owner chose for the reminders of one Subscription. It applies on all of the owner's devices.
public struct ReminderChoices: Hashable, Sendable {
    /// Turns off every reminder of the Subscription, for its Trial and its renewals.
    public var isOff: Bool
    /// Days before a Trial ends. Nil for the standard.
    public var trialDays: Int?
    /// Days before a renewal. Nil for the standard.
    public var renewalDays: Int?

    public init(isOff: Bool = false, trialDays: Int? = nil, renewalDays: Int? = nil) {
        self.isOff = isOff
        self.trialDays = trialDays
        self.renewalDays = renewalDays
    }
}

extension Subscription {
    /// What its next date is, if the owner can be reminded of it. Nil once it no longer renews.
    public var reminderEvent: Reminder.Event? {
        switch state {
        case .trial: .trialEnd
        case .active: .renewal
        case .cancelled, .ended: nil
        }
    }

    /// The standard number of days before its next date. Nil if it has no reminder unless the owner asks for one.
    public var standardReminderDays: Int? {
        switch reminderEvent {
        case .trialEnd: 2
        case .renewal where details.renewal.interval.isYearlyOrLonger: 7
        case .renewal, nil: nil
        }
    }

    /// The owner's choice for its next date.
    public var reminderTiming: ReminderTiming {
        if reminders.isOff { return .off }
        let days = reminderEvent == .trialEnd ? reminders.trialDays : reminders.renewalDays
        return days.map(ReminderTiming.daysBefore) ?? .standard
    }

    /// How many days before its next date the owner is reminded. Nil for no reminder.
    public var reminderDays: Int? {
        guard reminderEvent != nil else { return nil }
        return switch reminderTiming {
        case .standard: standardReminderDays
        case .daysBefore(let days): days
        case .off: nil
        }
    }

    /// The owner's choice for the kind of date that comes next. Turning reminders off applies to both kinds.
    mutating func setReminder(_ timing: ReminderTiming) {
        reminders.isOff = timing == .off
        guard timing != .off else { return }
        let days: Int? = if case .daysBefore(let days) = timing { days } else { nil }
        if reminderEvent == .trialEnd { reminders.trialDays = days } else { reminders.renewalDays = days }
    }

    /// Its reminders after `now`: always the next one, and any others that arrive up to `end`.
    func upcomingReminders(after now: Date, in timeZone: TimeZone, until end: CalendarDay) -> [Reminder] {
        var reminders: [Reminder] = []
        var subscription = self
        while let event = subscription.reminderEvent {
            if let days = subscription.reminderDays {
                let day = subscription.details.renewal.next.adding(days: -days)
                if day > end, !reminders.isEmpty { break }
                if day.date(at: Reminder.hour, in: timeZone) > now {
                    reminders.append(Reminder(subscription: subscription, event: event, day: day))
                }
                if day > end { break }
            } else if event == .renewal {
                break
            }
            // Once a Trial ends it is Active, and every renewal after that is like the one before.
            subscription.state = .active
            subscription.details.renewal.advance()
        }
        return reminders
    }
}

extension RenewalInterval {
    /// However it was entered: 12 months is a year too, and so are 52 weeks.
    var isYearlyOrLonger: Bool {
        switch unit {
        case .day: count >= 364
        case .week: count >= 52
        case .month: count >= 12
        case .year: count >= 1
        }
    }
}
