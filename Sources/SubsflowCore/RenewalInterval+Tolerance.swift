extension RenewalInterval {
    /// How many days a Receipt may be from a renewal date and still be for that renewal: a quarter of the interval,
    /// and at most two weeks. So 7 days for a monthly renewal, 1 for a weekly one, and none for a daily one. It can
    /// never be for two renewals at once.
    var tolerance: Int { min(approximateDays / 4, 14) }

    /// How many days apart two merged Subscriptions may show the same amount and still mean one Charge. Kept short, so
    /// that two real Charges are less likely to be taken for one.
    var sameChargeLimit: Int { min(tolerance, 3) }

    /// Whether both are equally long, such as 12 months and 1 year.
    func isSame(as other: RenewalInterval) -> Bool { exactly == other.exactly }

    private var approximateDays: Int {
        switch unit {
        case .day: count
        case .week: 7 * count
        case .month: 30 * count
        case .year: 365 * count
        }
    }

    private var exactly: RenewalInterval {
        switch unit {
        case .day, .month: self
        case .week: RenewalInterval(7 * count, .day)
        case .year: RenewalInterval(12 * count, .month)
        }
    }
}
