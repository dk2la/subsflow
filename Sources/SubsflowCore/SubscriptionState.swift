/// Where a Subscription stands. The raw values are stored, so they never change.
public enum SubscriptionState: String, Hashable, Sendable, CaseIterable {
    /// Free or discounted until the next renewal date, when it converts to its regular price.
    case trial
    /// Renews at its next renewal date.
    case active
    /// Won't renew, but stays usable until what would have been its next renewal date.
    case cancelled
    /// No longer usable or charged.
    case ended

    /// Whether a Charge follows on the next renewal date.
    public var renews: Bool { self == .trial || self == .active }

    /// The states the owner can change it to. An Ended one has no usable time left, so it can't become Cancelled.
    public var changes: [SubscriptionState] {
        Self.allCases.filter { $0 != self && !(self == .ended && $0 == .cancelled) }
    }

    /// The states that at least one of several Subscriptions can change to.
    public static func changes(for states: some Sequence<SubscriptionState>) -> [SubscriptionState] {
        let offered = Set(states.flatMap(\.changes))
        return allCases.filter(offered.contains)
    }
}

extension Subscription {
    /// Deals with every renewal date before today, and returns an expected Charge for each. The day itself still
    /// counts as upcoming, because its Receipt may yet arrive.
    mutating func catchUp(to today: CalendarDay) -> [Charge] {
        var charges: [Charge] = []
        while details.renewal.next < today, state != .ended {
            guard state.renews else {
                state = .ended
                return charges
            }
            state = .active
            let day = details.renewal.next
            charges.append(
                Charge(
                    id: Charge.renewalID(of: id, on: day), itemID: id, day: day, amount: details.price,
                    status: .expected))
            details.renewal.advance()
        }
        return charges
    }
}
