import Observation
import SubsflowCore

/// Connects the screens to the core. It holds what the core last reported and passes changes on, and has no
/// rules of its own.
@Observable
final class Library {
    private(set) var subscriptions = SubscriptionList()
    private(set) var usageBasedServices = UsageBasedServiceList()
    private(set) var charges = ChargeHistory()
    /// The day the rest was loaded for.
    private(set) var today: CalendarDay
    /// Why the data couldn't be loaded.
    private(set) var problem: String?
    /// What `undo()` would take back.
    private(set) var undoable: UndoableChange?
    /// Whether changes reach the owner's other devices.
    var syncStatus = SyncStatus.off(.notSetUp)
    private(set) var core: Subsflow

    init(core: Subsflow) {
        self.core = core
        today = core.today
    }

    /// Goes on with another core on the same data.
    func use(_ core: Subsflow) async {
        self.core = core
        await reload()
    }

    /// Asks the core again. Needed after any change that doesn't go through this class, and on a new day.
    func reload() async {
        undoable = await core.undoable
        do {
            let (subscriptions, charges) = (try await core.subscriptions(), try await core.charges())
            let services = try await core.usageBasedServices()
            (self.subscriptions, self.charges, today, problem) = (subscriptions, charges, core.today, nil)
            usageBasedServices = services
        } catch {
            problem = error.localizedDescription
        }
    }

    func add(_ details: SubscriptionDetails, state: SubscriptionState) async throws -> Subscription.ID {
        let id = try await core.add(details, state: state).id
        await reload()
        return id
    }

    func edit(_ id: Subscription.ID, _ details: SubscriptionDetails) async throws {
        try await core.edit(id, details)
        await reload()
    }

    func changeState(of ids: [Subscription.ID], to state: SubscriptionState) async throws {
        do {
            try await core.changeState(of: ids, to: state)
        } catch {
            await reload()  // Some of them may have changed.
            throw error
        }
        await reload()
    }

    func undo() async throws {
        do {
            try await core.undo()
        } catch {
            await reload()
            throw error
        }
        await reload()
    }

    func confirmCharge(_ id: Charge.ID) async throws {
        try await core.confirmCharge(id)
        await reload()
    }
}
