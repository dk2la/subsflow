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
    /// Follows the name while confirming, until the owner chooses one.
    var category: Category {
        get { chosenCategory ?? .suggested(for: name, kind: kind) }
        set { chosenCategory = newValue }
    }
    private var chosenCategory: Category?
    /// Chosen when confirming. Otherwise it is always a Subscription.
    var kind = ReceiptItem.Kind.subscription
    /// Chosen when adding. An edit doesn't change it.
    var state: SubscriptionState
    /// What the owner typed as the cancellation link. Nil until they change it.
    private var typedLink: String?
    private let today: CalendarDay
    /// Nil when adding.
    private let original: SubscriptionDetails?
    /// What the Receipts say. Nil unless confirming a Finding.
    private var suggested: FindingDetails?
    /// The day of the newest Receipt's Charge. Nil if there is none to confirm. The suggested next renewal follows it, until
    /// the owner chooses another one.
    var chargeDay: CalendarDay? {
        didSet {
            guard let chargeDay, chargeDay != oldValue, let old = suggested else { return }
            let new = old.charged(on: chargeDay)
            suggested = new
            let isUntouched = interval.flatMap { old.renewal(every: $0) }?.next == nextRenewal
            if isUntouched, let next = interval.flatMap({ new.renewal(every: $0) })?.next { nextRenewal = next }
        }
    }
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
        chosenCategory = category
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
        chosenCategory = details.category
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
    /// - Parameter kind: what it was read as.
    init(confirming suggested: FindingDetails, kind: ReceiptItem.Kind, today: CalendarDay) {
        name = suggested.name
        amount = suggested.price.flatMap { $0.amount > 0 ? Self.text($0.amount) : nil } ?? ""
        currency = suggested.price?.currency ?? ""
        intervalCount = suggested.interval.map { String($0.count) } ?? ""
        intervalUnit = suggested.interval?.unit ?? .month
        nextRenewal = suggested.renewal?.next ?? today
        needsNextRenewal = suggested.renewal == nil
        self.kind = kind
        state = suggested.state
        self.today = today
        original = nil
        self.suggested = suggested
        chargeDay = suggested.chargeDay
    }

    /// Whether there is a Charge to confirm. A Trial has none yet.
    var hasCharge: Bool { chargeDay != nil && (kind == .usageBased || state != .trial) }

    var correctedChargeDay: CalendarDay? { hasCharge ? chargeDay : nil }

    var chargeDayProblem: String? {
        correctedChargeDay.map { $0 > today } == true ? "This day is still to come." : nil
    }

    var currencies: [String] { Money.currencies(keeping: knownPrice?.currency) }

    /// Follows the name until the owner changes it. A new name the app has no link for keeps the original one.
    var cancellationLink: String {
        get { typedLink ?? (CancellationLink.known.page(for: name) ?? original?.cancellationPage)?.text ?? "" }
        set { if newValue != cancellationLink { typedLink = newValue } }
    }

    /// What to save, or nil while something is missing or wrong.
    var details: SubscriptionDetails? {
        guard let price, isCurrencyKnown, let interval, let link, !needsNextRenewal else { return nil }
        // Starts from the original schedule, which knows more than its next date.
        var renewal = original?.renewal ?? suggested?.renewal ?? RenewalSchedule(every: interval, next: nextRenewal)
        renewal.interval = interval
        renewal.next = nextRenewal
        let details = SubscriptionDetails(
            name: name, price: price, renewal: renewal, category: category, cancellationLink: link)
        return details.problems(today: today, replacing: original).isEmpty ? details : nil
    }

    /// The same for a Usage-based Service. The amount may be left empty if the newest Receipt shows none.
    var usageDetails: (details: UsageBasedServiceDetails, amount: Money?)? {
        let details = UsageBasedServiceDetails(name: name, category: category)
        guard details.problems.isEmpty else { return nil }
        if amount.isEmpty { return isAmountOptional ? (details, nil) : nil }
        guard let price, price.amount > 0, isCurrencyKnown else { return nil }
        return (details, price)
    }

    var canSave: Bool { chargeDayProblem == nil && (kind == .usageBased ? usageDetails != nil : details != nil) }

    /// Whether the currency is typed, because the Receipts can have any, instead of chosen.
    var typesCurrency: Bool { suggested != nil }

    var currencyProblem: String? { currency.isEmpty || isCurrencyKnown ? nil : "Enter a code such as THB." }

    /// What the Receipts gave stays as it is.
    private var isCurrencyKnown: Bool {
        !typesCurrency || currency == suggested?.price?.currency || Money.currency(typed: currency) != nil
    }

    /// Whether the Receipts were read. Otherwise everything is filled in by hand, and no detail is marked as missing.
    private var wasRead: Bool { suggested.map { !$0.name.isEmpty } ?? false }
    private var isAmountOptional: Bool { wasRead && (suggested?.price?.amount ?? 0) <= 0 }
    var isRenewalMissing: Bool { needsNextRenewal && wasRead }

    /// Starts from the day the Receipts point to at the entered interval, or else from today.
    mutating func chooseNextRenewal() {
        nextRenewal = interval.flatMap { suggested?.renewal(every: $0) }?.next ?? today
        needsNextRenewal = false
    }

    /// Whether the Receipts leave out the price or the interval, and it is still to be filled in.
    var isPriceMissing: Bool { wasRead && suggested?.price == nil && amount.isEmpty }
    var isIntervalMissing: Bool { wasRead && suggested?.interval == nil && intervalCount.isEmpty }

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
        if let knownPrice, amount == Self.text(knownPrice.amount) { return Money(knownPrice.amount, code) }
        return Money.amount(typed: amount).map { Money($0, code) }
    }

    private var code: String { typesCurrency ? Money.currency(typed: currency) ?? currency : currency }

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
