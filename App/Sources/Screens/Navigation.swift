import Observation
import SubsflowCore
import SwiftUI

/// What one window shows beside its list, or on top of it when there is room for one column.
@Observable
final class Navigation {
    enum Page: Hashable {
        case subscription(Subscription.ID)
        case settings
    }

    var page: Page?

    /// The Subscription being shown, if any.
    var subscriptionID: Subscription.ID? {
        get { if case .subscription(let id) = page { id } else { nil } }
        set { page = newValue.map(Page.subscription) }
    }

    /// Shows what one of the app's own links leads to.
    func open(_ url: URL) {
        if let link = SubscriptionLink(url) { page = .subscription(link.id) }
    }
}
