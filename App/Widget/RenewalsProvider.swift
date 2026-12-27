import Foundation
import SubsflowCore
import WidgetKit

nonisolated struct RenewalsEntry: TimelineEntry {
    enum Content {
        case renewals(UpcomingRenewals)
        /// The app hasn't saved anything the widget can read yet.
        case waitingForApp
        /// This build can't share anything with its widget.
        case notSetUp
    }

    let date: Date
    let content: Content
}

nonisolated struct RenewalsProvider: TimelineProvider {
    /// More than the largest widget has room for.
    private static let limit = 10
    /// The system asks for new entries every day. The rest are there in case it is late.
    private static let days = 14

    func placeholder(in context: Context) -> RenewalsEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (RenewalsEntry) -> Void) {
        completion(context.isPreview ? .sample : entries()[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RenewalsEntry>) -> Void) {
        let entries = entries()
        let policy: TimelineReloadPolicy = switch entries[0].content {
        // Every day, because the owner may have travelled to another time zone.
        case .renewals: .after(entries[1].date)
        // The app reloads the widget once it has saved something. This is for a file that can't be read right now,
        // as before the iPhone is first unlocked.
        case .waitingForApp: .after(Date(timeIntervalSinceNow: 15 * 60))
        case .notSetUp: .never
        }
        completion(Timeline(entries: entries, policy: policy))
    }

    /// Never empty.
    private func entries() -> [RenewalsEntry] {
        guard let shared = SharedForecast() else { return [RenewalsEntry(date: Date(), content: .notSetUp)] }
        guard let forecast = try? shared.read() else { return [RenewalsEntry(date: Date(), content: .waitingForApp)] }
        return forecast.days(from: Date(), in: .current, count: Self.days, limit: Self.limit).map {
            RenewalsEntry(date: $0.start, content: .renewals($0))
        }
    }
}

nonisolated extension RenewalsEntry {
    /// Made-up Subscriptions, for the widget gallery.
    static var sample: RenewalsEntry {
        let samples: [(String, Decimal, SubsflowCore.Category, SubscriptionState, Int)] = [
            ("Music", 11.99, .entertainment, .active, 2), ("Writing assistant", 20, .aiTools, .trial, 5),
            ("Rent", 850, .home, .active, 9), ("Cloud storage", 2.99, .work, .active, 12),
            ("Films", 13.99, .entertainment, .active, 17), ("Design tools", 24, .work, .active, 21),
            ("Internet", 35, .home, .active, 26), ("Newspaper", 9.5, .entertainment, .active, 28),
        ]
        let now = Date()
        let forecast = RenewalForecast(samples.map { name, price, category, state, days in
            let next = CalendarDay(now.addingTimeInterval(Double(days) * 86_400), in: .current)
            return Subscription(
                details: SubscriptionDetails(
                    name: name, price: Money(price, "EUR"),
                    renewal: RenewalSchedule(every: RenewalInterval(1, .month), next: next), category: category),
                state: state)
        })
        let today = forecast.days(from: now, in: .current, count: 1, limit: samples.count)[0]
        return RenewalsEntry(date: now, content: .renewals(today))
    }
}
