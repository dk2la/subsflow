import Foundation

/// When a Subscription renews: its interval and the next renewal date.
///
/// It remembers the day of the month, so a monthly renewal on 31 January goes to 28 February and then back to
/// 31 March.
public struct RenewalSchedule: Hashable, Sendable {
    public var interval: RenewalInterval
    /// Setting another date also changes the day of the month.
    public var next: CalendarDay {
        didSet { if next != oldValue { dayOfMonth = next.day } }
    }
    /// The day the renewal falls on in months that are long enough. Kept only so that it can be stored.
    public private(set) var dayOfMonth: Int

    /// - Parameter dayOfMonth: only for a schedule that was stored. Otherwise it is the day of `next`.
    public init(every interval: RenewalInterval, next: CalendarDay, dayOfMonth: Int? = nil) {
        self.interval = interval
        self.next = next
        self.dayOfMonth = dayOfMonth ?? next.day
    }

    /// Moves to the renewal after the next one.
    public mutating func advance() {
        switch interval.unit {
        case .day: next = next.adding(days: interval.count)
        case .week: next = next.adding(days: 7 * interval.count)
        case .month: advance(months: interval.count)
        case .year: advance(months: 12 * interval.count)
        }
    }

    private mutating func advance(months: Int) {
        let kept = dayOfMonth
        next = next.adding(months: months, dayOfMonth: kept)
        dayOfMonth = kept
    }
}
