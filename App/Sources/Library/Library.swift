import Observation
import SubsflowCore

/// Connects the screens to the core. It holds what the core last reported and passes changes on, and has no
/// rules of its own.
@Observable
final class Library {
    private(set) var subscriptions = SubscriptionList()
    /// Why the data couldn't be loaded.
    private(set) var problem: String?
    private let core: Subsflow

    init(core: Subsflow) { self.core = core }

    var today: CalendarDay { core.today }

    /// Asks the core again. Needed after any change that doesn't go through this class.
    func reload() async {
        do {
            subscriptions = try await core.subscriptions()
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    func add(_ details: SubscriptionDetails) async throws -> Subscription.ID {
        let id = try await core.add(details).id
        await reload()
        return id
    }

    func edit(_ id: Subscription.ID, _ details: SubscriptionDetails) async throws {
        try await core.edit(id, details)
        await reload()
    }
}
