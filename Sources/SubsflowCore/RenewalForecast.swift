import Foundation

/// What a widget needs to list the next renewals by itself, on any later day. The app saves it as a small file, so
/// that the widget never opens the owner's data.
public struct RenewalForecast: Hashable, Sendable {
    /// Those that renew, soonest first.
    private let subscriptions: [Subscription]

    public init(_ subscriptions: [Subscription]) {
        // Only what the widget shows, so that the forecast doesn't change with anything else.
        self.subscriptions = SubscriptionList(subscriptions).matching().filter(\.state.renews).map {
            Subscription(id: $0.id, details: $0.details, state: $0.state)
        }
    }

    /// The next renewals now, and then from the start of each following day, because dates pass without the app
    /// being opened.
    ///
    /// - Parameters:
    ///   - count: how many days, today included.
    ///   - limit: how many renewals to list at most.
    public func days(from now: Date, in timeZone: TimeZone, count: Int, limit: Int) -> [UpcomingRenewals] {
        let today = CalendarDay(now, in: timeZone)
        return (0..<count).map { offset in
            let day = today.adding(days: offset)
            return UpcomingRenewals(
                start: offset == 0 ? now : day.start(in: timeZone), day: day, renewals: renewals(on: day, limit: limit))
        }
    }

    private func renewals(on day: CalendarDay, limit: Int) -> [UpcomingRenewal] {
        let caughtUp = subscriptions.map { subscription in
            var subscription = subscription
            _ = subscription.catchUp(to: day)
            return subscription
        }
        return SubscriptionList(caughtUp).matching().prefix(limit).map(UpcomingRenewal.init)
    }
}

/// The next renewals as they stand on one day.
public struct UpcomingRenewals: Hashable, Sendable {
    /// From when this is right.
    public let start: Date
    public let day: CalendarDay
    /// Soonest first, one for each Subscription.
    public let renewals: [UpcomingRenewal]
}

/// The next renewal of a Subscription, or the end of its Trial.
public struct UpcomingRenewal: Hashable, Sendable, Identifiable {
    /// The Subscription's id.
    public let id: Subscription.ID
    public let name: String
    /// For a Trial, the regular price it converts to.
    public let price: Money
    public let category: Category
    public let state: SubscriptionState
    public let day: CalendarDay

    init(_ subscription: Subscription) {
        let details = subscription.details
        (id, name, price, category) = (subscription.id, details.name, details.price, details.category)
        (state, day) = (subscription.state, details.renewal.next)
    }
}

extension RenewalForecast: Codable {
    /// How one Subscription is written in the file.
    private struct Item: Codable {
        var id: UUID
        var name: String
        var price: Money
        var category: String
        var state: String
        var interval: RenewalInterval
        var next: String
        var dayOfMonth: Int
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(subscriptions.map {
            let (details, renewal) = ($0.details, $0.details.renewal)
            return Item(
                id: $0.id, name: details.name, price: details.price, category: details.category.rawValue,
                state: $0.state.rawValue, interval: renewal.interval, next: renewal.next.description,
                dayOfMonth: renewal.dayOfMonth)
        })
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        subscriptions = try container.decode([Item].self).map { item in
            guard let category = Category(rawValue: item.category), let state = SubscriptionState(rawValue: item.state),
                let next = CalendarDay(item.next), item.interval.count > 0
            else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown value") }
            return Subscription(
                id: item.id,
                details: SubscriptionDetails(
                    name: item.name, price: item.price,
                    renewal: RenewalSchedule(every: item.interval, next: next, dayOfMonth: item.dayOfMonth),
                    category: category),
                state: state)
        }
    }
}
