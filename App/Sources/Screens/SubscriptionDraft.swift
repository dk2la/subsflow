import Foundation
import SubsflowCore

/// The fields of the Subscription dialog while they are being filled in. Amounts and counts are still text.
struct SubscriptionDraft {
    var name: String
    var amount: String
    var currency: String
    var intervalCount: String
    var intervalUnit: RenewalInterval.Unit
    var nextRenewal: CalendarDay
    var category: Category
    /// Nil when adding.
    private let original: SubscriptionDetails?

    /// An empty draft for a new Subscription.
    init(category: Category, today: CalendarDay) {
        name = ""
        amount = ""
        currency = Money.currencies(keeping: nil)[0]
        intervalCount = "1"
        intervalUnit = .month
        nextRenewal = today
        self.category = category
        original = nil
    }

    init(editing details: SubscriptionDetails) {
        name = details.name
        amount = Self.text(details.price.amount)
        currency = details.price.currency
        intervalCount = String(details.renewal.interval.count)
        intervalUnit = details.renewal.interval.unit
        nextRenewal = details.renewal.next
        category = details.category
        original = details
    }

    var currencies: [String] { Money.currencies(keeping: original?.price.currency) }

    /// What to save, or nil while something is missing or wrong.
    var details: SubscriptionDetails? {
        guard let price, let interval else { return nil }
        // Starts from the original schedule, which knows more than its next date.
        var renewal = original?.renewal ?? RenewalSchedule(every: interval, next: nextRenewal)
        renewal.interval = interval
        renewal.next = nextRenewal
        let details = SubscriptionDetails(name: name, price: price, renewal: renewal, category: category)
        return details.problems.isEmpty ? details : nil
    }

    /// Nothing to say while the field is still empty: Save is off anyway.
    var amountProblem: String? {
        amount.isEmpty || price.map { $0.amount > 0 } == true ? nil : "Enter an amount such as 12.99."
    }

    var intervalProblem: String? {
        intervalCount.isEmpty || interval.map { $0.count > 0 } == true ? nil : "Enter a number from 1 to 999."
    }

    private var price: Money? {
        // An untouched amount stays exactly as it is, even one that couldn't be typed here.
        if let original, amount == Self.text(original.price.amount) { return Money(original.price.amount, currency) }
        return Money.amount(typed: amount).map { Money($0, currency) }
    }

    private var interval: RenewalInterval? {
        let text = intervalCount.trimmingCharacters(in: .whitespaces)
        guard text.count <= 3 else { return nil }
        return Int(text).map { RenewalInterval($0, intervalUnit) }
    }

    /// With at least two decimals, unless it is a whole number: `850`, `34.50`.
    private static func text(_ amount: Decimal) -> String {
        let text = NSDecimalNumber(decimal: amount).description(withLocale: Locale(identifier: "en_US_POSIX"))
        guard let point = text.firstIndex(of: ".") else { return text }
        return text.distance(from: point, to: text.endIndex) == 2 ? text + "0" : text
    }
}
