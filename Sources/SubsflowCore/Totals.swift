import Foundation

/// What all Subscriptions in one currency cost together.
public struct CurrencyTotal: Hashable, Sendable {
    public var monthly: Money
    public var yearly: Money

    public init(monthly: Money, yearly: Money) {
        self.monthly = monthly
        self.yearly = yearly
    }

    public var currency: String { monthly.currency }
}

extension SubscriptionList {
    /// What the owner is committed to paying: Active Subscriptions and Trials, a Trial at its regular price. One
    /// total per currency, in the order of the currency codes.
    public var totals: [CurrencyTotal] {
        Dictionary(grouping: matching().filter(\.state.renews), by: \.details.price.currency)
            .map { currency, subscriptions in
                let yearly = subscriptions.reduce(0) { $0 + $1.details.yearlyCost }
                return CurrencyTotal(
                    monthly: Money(yearly / 12, currency).rounded, yearly: Money(yearly, currency).rounded)
            }
            .sorted { $0.currency < $1.currency }
    }
}

extension ChargeHistory {
    /// What was actually spent on some items in the calendar month of a day. Only confirmed Charges count. One
    /// total per currency, in the order of the currency codes.
    public func spent(on items: [UUID], inMonthOf day: CalendarDay) -> [Money] {
        let charges = items.flatMap(of).filter {
            $0.status == .confirmed && ($0.day.year, $0.day.month) == (day.year, day.month)
        }
        return Dictionary(grouping: charges, by: \.amount.currency)
            .map { currency, charges in Money(charges.reduce(0) { $0 + $1.amount.amount }, currency).rounded }
            .sorted { $0.currency < $1.currency }
    }
}

extension SubscriptionDetails {
    /// The price for a year, not rounded. A twelfth of it is the monthly cost.
    var yearlyCost: Decimal { price.amount * renewal.interval.unit.perYear / Decimal(renewal.interval.count) }
}

extension RenewalInterval.Unit {
    /// 52 weeks and 365 days, so that a total can be checked by hand.
    fileprivate var perYear: Decimal {
        switch self {
        case .day: 365
        case .week: 52
        case .month: 12
        case .year: 1
        }
    }
}

extension Money {
    /// Rounded to the smallest unit the currency has: cents for `EUR`, whole yen for `JPY`.
    fileprivate var rounded: Money {
        var digits: Int32 = 2
        var increment = 0.0
        CFNumberFormatterGetDecimalInfoForCurrencyCode(currency as CFString, &digits, &increment)
        var (exact, rounded) = (amount, Decimal())
        NSDecimalRound(&rounded, &exact, Int(digits), .plain)
        return Money(rounded, currency)
    }
}
