import Foundation

/// A day such as 31 January 2027, with no time and no time zone. It stays the same day wherever the owner is.
/// Always a day of the Gregorian calendar, whichever calendar the device uses.
public struct CalendarDay: Hashable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    /// The day it is at `date` in a time zone.
    public init(_ date: Date, in timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        (year, month, day) = (parts.year!, parts.month!, parts.day!)
    }

    private init(year: Int, month: Int, day: Int) {
        (self.year, self.month, self.day) = (year, month, day)
    }

    /// Noon UTC on this day, for formatters and date pickers. Give those `CalendarDay.calendar` as well.
    public var date: Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    /// The Gregorian calendar in UTC, which turns `date` back into the same day.
    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
}

extension CalendarDay: LosslessStringConvertible {
    /// Such as `2027-01-31`. Nil if there is no such day.
    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2] else { return nil }
        self.init(year: year, month: month, day: day)
        guard DateComponents(year: year, month: month, day: day).isValidDate(in: Self.calendar) else { return nil }
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }
}

/// As its text, such as `2027-01-31`.
extension CalendarDay: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let day = CalendarDay(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a day")
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

extension CalendarDay: Comparable {
    public static func < (a: CalendarDay, b: CalendarDay) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }
}

extension CalendarDay {
    /// The moment it is that hour on this day in a time zone.
    func date(at hour: Int, in timeZone: TimeZone) -> Date {
        var calendar = Self.calendar
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// The moment this day begins in a time zone. Usually midnight, unless the clocks change then.
    func start(in timeZone: TimeZone) -> Date {
        var calendar = Self.calendar
        calendar.timeZone = timeZone
        return calendar.startOfDay(for: date(at: 12, in: timeZone))
    }

    func adding(days: Int) -> CalendarDay {
        CalendarDay(Self.calendar.date(byAdding: .day, value: days, to: date)!, in: .gmt)
    }

    /// How many days later the other day is.
    func days(to other: CalendarDay) -> Int {
        Self.calendar.dateComponents([.day], from: date, to: other.date).day!
    }

    /// The given day of the month that many months later, or that month's last day if it is shorter.
    func adding(months: Int, dayOfMonth: Int) -> CalendarDay {
        let first = CalendarDay(year: year, month: month, day: 1).date
        let target = Self.calendar.date(byAdding: .month, value: months, to: first)!
        let length = Self.calendar.range(of: .day, in: .month, for: target)!.count
        let month = CalendarDay(target, in: .gmt)
        return CalendarDay(year: month.year, month: month.month, day: min(dayOfMonth, length))
    }
}
