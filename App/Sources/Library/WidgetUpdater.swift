import Foundation
import SubsflowCore
import WidgetKit

/// Tells the widget about every change. Create it only for the owner's own data, not for a store used for testing.
final class WidgetUpdater {
    private struct Update: Equatable {
        let forecast: RenewalForecast
        // The widget works out its days from these.
        let today: CalendarDay
        let timeZone: String
    }

    private let shared: SharedForecast
    private var last: Update?

    /// Nil if this build isn't set up for widgets.
    init?() {
        guard let shared = SharedForecast() else { return nil }
        self.shared = shared
    }

    /// Does nothing if the widget already knows, because the system limits how often it reloads.
    func update(with subscriptions: SubscriptionList, today: CalendarDay) {
        let update = Update(
            forecast: RenewalForecast(subscriptions.matching()), today: today, timeZone: TimeZone.current.identifier)
        // If the file can't be written, the next reload tries again.
        guard update != last, (try? shared.write(update.forecast)) != nil else { return }
        last = update
        WidgetCenter.shared.reloadTimelines(ofKind: SharedForecast.widgetKind)
    }
}
