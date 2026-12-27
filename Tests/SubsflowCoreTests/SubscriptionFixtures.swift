import SubsflowCore

extension CalendarDay {
    /// A day written as `2027-01-31`.
    static func on(_ text: String) -> CalendarDay { CalendarDay(text)! }
}

extension SubscriptionDetails {
    /// A made-up Subscription. A test names only the details it is about.
    static func sample(
        _ name: String = "Rent", price: Money = Money(850, "EUR"), every interval: RenewalInterval = .init(1, .month),
        next: String = "2027-01-31", category: SubsflowCore.Category = .home
    ) -> SubscriptionDetails {
        SubscriptionDetails(
            name: name, price: price, renewal: RenewalSchedule(every: interval, next: .on(next)), category: category)
    }
}
