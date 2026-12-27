import Foundation

/// The last day the owner decided each detail that Receipts can change, when they started tracking it. Only a later
/// Receipt changes it again. Nil if the owner never did.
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

/// Something the owner decided later on about a detail that Receipts can change as well. It holds only what they
/// changed, so whatever else a Receipt shows still counts, whenever it is found.
public struct OwnerChange: Hashable, Sendable, Codable {
    /// Tells it from any other one, on every device.
    public let id: UUID
    /// Where it comes among the others.
    public let order: Int
    /// When the owner decided it, and the day it was where they were.
    public let time: Date
    public let day: CalendarDay
    /// Receipts dated up to this day don't change it.
    public let until: CalendarDay
    public var price: Money?
    public var interval: RenewalInterval?
    public var next: RenewalDate?
    public var state: SubscriptionState?

    /// A renewal date, with the day of the month it falls on in months that are long enough.
    public struct RenewalDate: Hashable, Sendable, Codable {
        public let day: CalendarDay
        public let dayOfMonth: Int

        init(_ schedule: RenewalSchedule) { (day, dayOfMonth) = (schedule.next, schedule.dayOfMonth) }

        func schedule(every interval: RenewalInterval) -> RenewalSchedule {
            RenewalSchedule(every: interval, next: day, dayOfMonth: dayOfMonth)
        }
    }

    /// What differs between two versions of a Subscription. Nil if it is nothing that Receipts could change as well.
    init?(from old: Subscription, to new: Subscription, time: Date, day: CalendarDay, until: CalendarDay) {
        id = UUID()
        order = (old.changes.last?.order ?? 0) + 1
        (self.time, self.day, self.until) = (time, day, until)
        if new.details.price != old.details.price { price = new.details.price }
        if new.details.renewal.interval != old.details.renewal.interval { interval = new.details.renewal.interval }
        let (date, before) = (RenewalDate(new.details.renewal), RenewalDate(old.details.renewal))
        if date != before { next = date }
        if new.state != old.state { state = new.state }
        if price == nil, interval == nil, next == nil, state == nil { return nil }
    }
}

extension Subsflow {
    /// The day of something the owner does now. Receipts count in UTC, so that every device agrees. Where the owner is
    /// it may be a day later or earlier, and the later one keeps the owner's word above the Receipts of that day.
    var decisionDay: CalendarDay { max(today, CalendarDay(now(), in: .gmt)) }
}

extension Subscription {
    /// The last day the owner decided the price, taking this many of their changes into account.
    func priceDecided(after count: Int) -> CalendarDay? {
        changes.prefix(count).last { $0.price != nil }?.until ?? decisions.price
    }

    /// The same without what the owner did about the state on one day.
    func withoutStateChanges(on day: CalendarDay) -> Subscription {
        var subscription = self
        subscription.changes = changes.compactMap { change in
            guard change.day == day, change.state != nil else { return change }
            var rest = change
            rest.state = nil
            return rest.price == nil && rest.interval == nil && rest.next == nil ? nil : rest
        }
        return subscription
    }
}
