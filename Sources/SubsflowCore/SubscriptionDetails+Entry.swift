import Foundation

// What the owner may enter by hand.

extension SubscriptionDetails {
    public enum Problem: Hashable, Sendable {
        /// The name is blank.
        case name
        /// The price isn't more than zero.
        case price
        /// The interval isn't between 1 and 999 units.
        case interval
        /// The next renewal is more than a year ago, which is most likely a mistyped year.
        case nextRenewal
    }

    /// What must change before these details can be saved.
    /// - Parameter original: the details they replace, if any. Its renewal date is accepted however old it is.
    public func problems(today: CalendarDay, replacing original: SubscriptionDetails? = nil) -> Set<Problem> {
        var problems = Set<Problem>()
        if trimmedName.isEmpty { problems.insert(.name) }
        if !(price.amount > 0) { problems.insert(.price) }
        if !(1...999).contains(renewal.interval.count) { problems.insert(.interval) }
        if !renewal.next.canBeNextRenewal(today: today, replacing: original?.renewal.next) { problems.insert(.nextRenewal) }
        return problems
    }

    /// The details as they are saved. Throws if there are problems.
    func checked(today: CalendarDay, replacing original: SubscriptionDetails? = nil) throws -> SubscriptionDetails {
        let problems = problems(today: today, replacing: original)
        guard problems.isEmpty else { throw SubscriptionError.invalid(problems) }
        var details = self
        details.name = trimmedName
        return details
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension CalendarDay {
    /// Whether the owner may enter this day as the next renewal: not more than a year ago, unless it was that already.
    public func canBeNextRenewal(today: CalendarDay, replacing original: CalendarDay? = nil) -> Bool {
        self == original || self >= today.adding(months: -12, dayOfMonth: today.day)
    }
}

extension Money {
    /// The currencies to offer for a price entered by hand. A price that already has another one keeps it.
    public static func currencies(keeping current: String?) -> [String] {
        let offered = ["EUR", "USD"]
        guard let current, !offered.contains(current) else { return offered }
        return offered + [current]
    }

    /// Reads a currency code such as `THB`, in either case. Nil if there is no such currency in use.
    public static func currency(typed text: String) -> String? {
        let code = text.trimmingCharacters(in: .whitespaces).uppercased()
        return Locale.commonISOCurrencyCodes.contains(code) ? code : nil
    }

    /// The amount as it can be typed: with two decimals, unless it is a whole number or has more. `850`, `34.50`.
    public var typedAmount: String {
        let text = amount.plainText
        guard let point = text.firstIndex(of: ".") else { return text }
        return text.distance(from: point, to: text.endIndex) == 2 ? text + "0" : text
    }

    /// Reads an amount such as `12.99`, `12,99` or `1 299.50`. Nil if it isn't clearly one, which includes
    /// `1,299`.
    public static func amount(typed text: String) -> Decimal? {
        let digits = text.filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
        guard digits.wholeMatch(of: /[0-9]{1,9}(\.[0-9]{1,2})?/) != nil else { return nil }
        return Decimal(string: digits, locale: Locale(identifier: "en_US_POSIX"))
    }
}

extension Decimal {
    /// Such as `1234.5`, whatever the device's region.
    var plainText: String { NSDecimalNumber(decimal: self).description(withLocale: Locale(identifier: "en_US_POSIX")) }
}
