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
    /// Chosen when adding. An edit doesn't change it.
    var state: SubscriptionState
    /// What the owner typed as the cancellation link. Nil until they change it.
    private var typedLink: String?
    private let today: CalendarDay
    /// Nil when adding.
    private let original: SubscriptionDetails?
    /// What the Receipts say. Nil unless confirming a Finding.
    private let suggested: FindingDetails?
    /// True while the Receipts don't say when it renews and the owner hasn't chosen a day.
    private(set) var needsNextRenewal = false

    /// An empty draft for a new Subscription.
    init(category: Category, today: CalendarDay) {
        name = ""
        amount = ""
        currency = Money.currencies(keeping: nil)[0]
        intervalCount = "1"
        intervalUnit = .month
        nextRenewal = today
        self.category = category
        state = .active
        self.today = today
        original = nil
        suggested = nil
    }

    init(editing subscription: Subscription, today: CalendarDay) {
        let details = subscription.details
        name = details.name
        amount = Self.text(details.price.amount)
        currency = details.price.currency
        intervalCount = String(details.renewal.interval.count)
        intervalUnit = details.renewal.interval.unit
        nextRenewal = details.renewal.next
        category = details.category
        state = subscription.state
        typedLink =
            switch details.cancellationLink {
            case .known: nil
            case .own(let link): link.text
            case .removed: ""
            }
        self.today = today
        original = details
        suggested = nil
    }

    /// What the Receipts say, with everything they leave out still to be filled in.
    init(confirming suggested: FindingDetails, category: Category, today: CalendarDay) {
        name = suggested.name
        amount = suggested.price.map { Self.text($0.amount) } ?? ""
        currency = suggested.price?.currency ?? Money.currencies(keeping: nil)[0]
        intervalCount = suggested.interval.map { String($0.count) } ?? ""
        intervalUnit = suggested.interval?.unit ?? .month
        nextRenewal = suggested.renewal?.next ?? today
        needsNextRenewal = suggested.renewal == nil
        self.category = category
        state = suggested.state
        self.today = today
        original = nil
        self.suggested = suggested
    }

    var currencies: [String] { Money.currencies(keeping: knownPrice?.currency) }

    /// Follows the name until the owner changes it. A new name the app has no link for keeps the original one.
    var cancellationLink: String {
        get { typedLink ?? (CancellationLink.known.page(for: name) ?? original?.cancellationPage)?.text ?? "" }
        set { if newValue != cancellationLink { typedLink = newValue } }
    }

    /// What to save, or nil while something is missing or wrong.
    var details: SubscriptionDetails? {
        guard let price, let interval, let link, !needsNextRenewal else { return nil }
        // Starts from the original schedule, which knows more than its next date.
        var renewal = original?.renewal ?? suggested?.renewal ?? RenewalSchedule(every: interval, next: nextRenewal)
        renewal.interval = interval
        renewal.next = nextRenewal
        let details = SubscriptionDetails(
            name: name, price: price, renewal: renewal, category: category, cancellationLink: link)
        return details.problems(today: today, replacing: original).isEmpty ? details : nil
    }

    /// Starts from the day the Receipts point to at the entered interval, or else from today.
    mutating func chooseNextRenewal() {
        nextRenewal = interval.flatMap { suggested?.renewal(every: $0) }?.next ?? today
        needsNextRenewal = false
    }

    /// Whether the Receipts leave out the price or the interval, and it is still to be filled in.
    var isPriceMissing: Bool { suggested != nil && suggested?.price == nil && amount.isEmpty }
    var isIntervalMissing: Bool { suggested != nil && suggested?.interval == nil && intervalCount.isEmpty }

    /// Nothing to say while the field is still empty: Save is off anyway.
    var amountProblem: String? {
        amount.isEmpty || price.map { $0.amount > 0 } == true ? nil : "Enter an amount such as 12.99."
    }

    var intervalProblem: String? {
        intervalCount.isEmpty || interval.map { $0.count > 0 } == true ? nil : "Enter a number from 1 to 999."
    }

    var nextRenewalProblem: String? {
        // Only the date matters here, so the rest is made to be right.
        let details = SubscriptionDetails(
            name: "-", price: Money(1, currency), renewal: RenewalSchedule(every: .init(1, .month), next: nextRenewal),
            category: category)
        return details.problems(today: today, replacing: original).contains(.nextRenewal)
            ? "This is more than a year ago." : nil
    }

    var cancellationLinkProblem: String? { link == nil ? "Enter a web address such as example.com/cancel." : nil }

    private var link: CancellationLink? { CancellationLink(typed: cancellationLink, for: name) }

    private var price: Money? {
        // An untouched amount stays exactly as it is, even one that couldn't be typed here.
        if let knownPrice, amount == Self.text(knownPrice.amount) { return Money(knownPrice.amount, currency) }
        return Money.amount(typed: amount).map { Money($0, currency) }
    }

    private var knownPrice: Money? { original?.price ?? suggested?.price }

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
