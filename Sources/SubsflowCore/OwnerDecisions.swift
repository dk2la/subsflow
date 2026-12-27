import Foundation

/// The last day the owner decided each detail that Receipts can change. Only a later Receipt changes it again. Nil if
/// the owner never did.
public struct OwnerDecisions: Hashable, Sendable {
    public var price: CalendarDay?
    /// The next renewal date and the interval.
    public var renewal: CalendarDay?
    public var state: CalendarDay?

    public init(price: CalendarDay? = nil, renewal: CalendarDay? = nil, state: CalendarDay? = nil) {
        (self.price, self.renewal, self.state) = (price, renewal, state)
    }

    /// Everything was decided on one day.
    public init(on day: CalendarDay) { self.init(price: day, renewal: day, state: day) }
}

extension Subsflow {
    /// The day of something the owner does now. Receipts count in UTC, so that every device agrees. Where the owner is
    /// it may be a day later or earlier, and the later one keeps the owner's word above the Receipts of that day.
    var decisionDay: CalendarDay { max(today, CalendarDay(now(), in: .gmt)) }
}

extension Subscription {
    /// Records what the owner changed. False if it is nothing that Receipts could change as well.
    mutating func recordDecisions(since before: Subscription, on day: CalendarDay) -> Bool {
        let (new, old) = (details, before.details)
        guard new.price != old.price || new.renewal != old.renewal || state != before.state else { return false }
        if new.price != old.price { decisions.price = day }
        if new.renewal != old.renewal { decisions.renewal = day }
        if state != before.state {
            decisions.state = day
            // Taking it up again starts from the next renewal date, whatever happened before.
            if state.renews, !before.state.renews { decisions.renewal = day }
        }
        return true
    }
}
