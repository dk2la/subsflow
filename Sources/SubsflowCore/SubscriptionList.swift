import Foundation

/// All tracked Subscriptions at one moment.
public struct SubscriptionList: Hashable, Sendable {
    private let all: [Subscription]

    init(_ all: [Subscription]) { self.all = all }

    /// A list with nothing in it.
    public init() { self.init([]) }

    /// The Subscription with this id, or the one it was merged into. So links to it keep working.
    public subscript(id: Subscription.ID) -> Subscription? {
        all.first { $0.id == id } ?? all.first { $0.merged?.ids.contains(id) == true }
    }

    /// The number in a Category, or in all of them.
    public func count(in category: Category?) -> Int {
        matching(SubscriptionQuery(category: category)).count
    }

    public func matching(_ query: SubscriptionQuery = SubscriptionQuery()) -> [Subscription] {
        all.filter(query.includes).sorted(by: query.order.areInOrder)
    }
}

/// Which Subscriptions to list, and in what order.
public struct SubscriptionQuery: Hashable, Sendable {
    /// Nil for every Category.
    public var category: Category?
    /// Part of a name. Case and accents don't matter.
    public var search: String
    public var order: SubscriptionOrder

    public init(category: Category? = nil, search: String = "", order: SubscriptionOrder = .nextRenewal) {
        self.category = category
        self.search = search
        self.order = order
    }

    func includes(_ subscription: Subscription) -> Bool {
        let search = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return (category == nil || subscription.details.category == category)
            && (search.isEmpty || subscription.details.name.localizedStandardContains(search))
    }
}

public enum SubscriptionOrder: Hashable, Sendable, CaseIterable {
    /// Soonest first. Those that no longer renew come last: Cancelled ones by their last usable day, then Ended ones.
    case nextRenewal
    /// Highest monthly cost first, one currency after the other, because prices are never converted.
    case price
    case name

    /// Equal ones follow by name, then renewal date, then id, so the order never changes by itself.
    func areInOrder(_ a: Subscription, _ b: Subscription) -> Bool {
        let (left, right) = (a.details, b.details)
        switch self {
        case .nextRenewal where rank(a.state) != rank(b.state):
            return rank(a.state) < rank(b.state)
        case .nextRenewal where a.state != .ended && left.renewal.next != right.renewal.next:
            return left.renewal.next < right.renewal.next
        case .price where left.price.currency != right.price.currency:
            return left.price.currency < right.price.currency
        case .price where left.yearlyCost != right.yearlyCost:
            return left.yearlyCost > right.yearlyCost
        default:
            let names = left.name.localizedStandardCompare(right.name)
            if names != .orderedSame { return names == .orderedAscending }
            return (left.renewal.next, a.id.uuidString) < (right.renewal.next, b.id.uuidString)
        }
    }

    private func rank(_ state: SubscriptionState) -> Int { state.renews ? 0 : state == .cancelled ? 1 : 2 }
}
