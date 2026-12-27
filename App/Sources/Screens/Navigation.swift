import Observation
import SubsflowCore
import SwiftUI

/// What one window shows beside its list, or on top of it when there is room for one column.
@Observable
final class Navigation {
    enum Page: Hashable {
        /// A Subscription or a Usage-based Service.
        case item(UUID)
        case settings
    }

    var page: Page?

    /// The id of the Subscription or Usage-based Service being shown, if any.
    var itemID: UUID? {
        get { if case .item(let id) = page { id } else { nil } }
        set { page = newValue.map(Page.item) }
    }

    /// Shows what one of the app's own links leads to.
    func open(_ url: URL) {
        if let link = SubscriptionLink(url) { page = .item(link.id) }
    }
}
