/// A Charge that the owner enters by hand.
public struct ChargeDetails: Hashable, Sendable {
    public enum Problem: Hashable, Sendable {
        /// The amount isn't more than zero.
        case amount
        /// The day is still to come.
        case day
    }

    public var amount: Money
    public var day: CalendarDay

    public init(amount: Money, day: CalendarDay) {
        self.amount = amount
        self.day = day
    }

    /// What must change before this Charge can be added.
    public func problems(today: CalendarDay) -> Set<Problem> {
        var problems = Set<Problem>()
        if !(amount.amount > 0) { problems.insert(.amount) }
        if day > today { problems.insert(.day) }
        return problems
    }
}
