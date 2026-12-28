/// Where a Subscription stands. The raw values are stored, so they never change.
public enum SubscriptionState: String, Hashable, Sendable, CaseIterable, Codable {
    /// Free or discounted until the next renewal date, when it converts to its regular price.
    case trial
    /// Renews at its next renewal date.
    case active
    /// Won't renew, but stays usable until what would have been its next renewal date.
    case cancelled
    /// No longer usable or charged.
    case ended

    /// As it is written everywhere.
    public var name: String {
        switch self {
        case .trial: "Trial"
        case .active: "Active"
        case .cancelled: "Cancelled"
        case .ended: "Ended"
        }
    }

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
