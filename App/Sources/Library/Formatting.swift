import Foundation
import SubsflowCore

// How the core's values are written. The interface is in English whatever language the device uses.

private let english = Locale(identifier: "en_US")

extension Money {
    /// Such as `€12.99`.
    var text: String { amount.formatted(.currency(code: currency).locale(english)) }
}

extension CalendarDay {
    /// Such as `2 January 2027`.
    var text: String { text("d MMMM y") }

    /// Such as `2 Jan`, with the year unless the day is within the next twelve months.
    func shortText(today: CalendarDay) -> String {
        let isInNextYear = self >= today && (year, month, day) < (today.year + 1, today.month, today.day)
        return text(isInNextYear ? "d MMM" : "d MMM y")
    }

    private func text(_ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.calendar = Self.calendar
        formatter.timeZone = Self.calendar.timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

extension Date {
    /// The day here, such as `2 January 2027`.
    var dayText: String { CalendarDay(self, in: .current).text }

    /// Such as `2 January 2027, 14:05`.
    var momentText: String { "\(dayText), \(formatted(.dateTime.hour().minute().locale(Locale(identifier: "en_GB"))))" }
}

extension RenewalInterval {
    /// Such as `Monthly` or `Every 3 months`.
    var text: String {
        guard count == 1 else { return "Every \(count) \(unit.name(count: count))" }
        return switch unit {
        case .day: "Daily"
        case .week: "Weekly"
        case .month: "Monthly"
        case .year: "Yearly"
        }
    }
}

extension RenewalInterval.Unit {
    func name(count: Int) -> String { count == 1 ? rawValue : rawValue + "s" }
}
