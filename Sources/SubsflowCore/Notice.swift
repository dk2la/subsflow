import Foundation

/// Something unusual that a Receipt showed about a Subscription, for the owner to see. It stays until they have, on
/// all of their devices.
public struct Notice: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case priceChange(from: Terms, to: Terms)
        /// A Charge was taken although the owner had recorded that they cancelled, or that it had Ended.
        case chargeAfterCancelling(Money)
        /// A new Trial started although the Subscription had Ended. It stays Ended until the owner says otherwise.
        case trialAfterEnding
    }

    /// What is paid, and how often.
    public struct Terms: Hashable, Sendable {
        public var price: Money
        public var interval: RenewalInterval

        public init(price: Money, interval: RenewalInterval) {
            self.price = price
            self.interval = interval
        }
    }

    /// The same on every device.
    public let id: String
    public let subscriptionID: Subscription.ID
    public let kind: Kind
    /// The day of the Charge.
    public let day: CalendarDay
    /// Opens the Receipt in Gmail.
    public let link: URL
}

/// Where the core keeps which Notices the owner has seen.
public protocol NoticeStorage: Sendable {
    func seenNotices() async throws -> Set<Notice.ID>

    func setSeen(_ isSeen: Bool, _ id: Notice.ID) async throws
}

extension Subsflow {
    /// What the owner should still see, newest first.
    public func notices() async throws -> [Notice] {
        let seen = try await storage.seenNotices()
        return try await reconciled().subscriptions.flatMap { $0.notices(seen: seen) }
            .sorted { ($0.day, $0.id) > ($1.day, $1.id) }
    }

    /// Records that the owner has seen a Notice. Price changes of that Subscription from before it are done as well.
    public func markSeen(_ id: Notice.ID) async throws { try await markSeen([id]) }

    /// Does the same for several, as one step to undo.
    public func markSeen(_ ids: [Notice.ID]) async throws {
        let seen = try await notices().filter { ids.contains($0.id) }
        guard !seen.isEmpty else { return }
        for notice in seen { try await storage.setSeen(true, notice.id) }
        var items: [Subscription.ID] = []
        for notice in seen where !items.contains(notice.subscriptionID) { items.append(notice.subscriptionID) }
        await record(UndoableChange(.sawNotice, items)) { core in
            for notice in seen { try await core.storage.setSeen(false, notice.id) }
        }
    }
}
