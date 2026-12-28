import Observation
import SubsflowCore

/// Connects the screens to the core. It holds what the core last reported and passes changes on, and has no
/// rules of its own.
@Observable
final class Library {
    private(set) var subscriptions = SubscriptionList()
    private(set) var usageBasedServices = UsageBasedServiceList()
    private(set) var charges = ChargeHistory()
    /// What the owner should still see, newest first.
    private(set) var notices: [Notice] = []
    /// The day the rest was loaded for.
    private(set) var today: CalendarDay
    /// Why the data couldn't be loaded.
    private(set) var problem: String?
    /// What `undo()` would take back.
    private(set) var undoable: UndoableChange?
    /// This device's reminders, which follow every change made here.
    let reminders: Reminders
    /// Nil if this build has no widget to update, or the data isn't the owner's.
    private let widget: WidgetUpdater?
    /// The Mailboxes, their Scans, and what waits for review.
    let scans: Scans
    /// What reads Receipts on this device, and what goes to OpenRouter.
    let openRouter: OpenRouterAccess
    /// Whether changes reach the owner's other devices.
    var syncStatus = SyncStatus.off(.notSetUp)
    private(set) var core: Subsflow

    init(core: Subsflow, reminders: Reminders, widget: WidgetUpdater? = nil) {
        self.core = core
        self.reminders = reminders
        self.widget = widget
        today = core.today
        scans = Scans(core: core)
        openRouter = OpenRouterAccess(core: core)
        scans.changed = { [weak self] in await self?.reload() }
        openRouter.changed = { [weak self] in await self?.reload() }
    }

    /// Goes on with another core on the same data.
    func use(_ core: Subsflow) async {
        self.core = core
        scans.use(core)
        openRouter.use(core)
        await reload()
    }

    /// Asks the core again. Needed after any change that doesn't go through this class, and on a new day.
    func reload() async {
        undoable = await core.undoable
        await openRouter.reload()
        do {
            let (subscriptions, charges) = (try await core.subscriptions(), try await core.charges())
            try await scans.reload()
            let (services, notices) = (try await core.usageBasedServices(), try await core.notices())
            (self.subscriptions, self.charges, today, problem) = (subscriptions, charges, core.today, nil)
            (usageBasedServices, self.notices) = (services, notices)
            widget?.update(with: subscriptions, today: today)
        } catch {
            problem = error.localizedDescription
        }
        // Not awaited, because it may wait for the owner to allow notifications.
        Task { await reminders.refresh(from: core) }
    }

    /// The owner opened the app or came back to it. The Scans that are due start, and nothing waits for them.
    func opened() async {
        await reload()
        await scans.startDue()
        await scans.askForBackgroundTime()
    }

    /// Runs the Scans that are due while the owner isn't there. Afterwards the reminders and the widget are up to date.
    /// Cancel the task to stop early.
    func scanInBackground() async {
        // Also tells what another device found meanwhile.
        await reload()
        await scans.runDue()
        await reminders.refresh(from: core)
    }

    func add(_ details: SubscriptionDetails, state: SubscriptionState) async throws -> Subscription.ID {
        let id = try await core.add(details, state: state).id
        await reload()
        return id
    }

    /// - Parameter original: the details the owner started from.
    func edit(
        _ id: Subscription.ID, _ details: SubscriptionDetails, from original: SubscriptionDetails
    ) async throws {
        try await core.edit(id, details, from: original)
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

    func setReminder(of id: Subscription.ID, to timing: ReminderTiming) async throws {
        try await core.setReminder(of: id, to: timing)
        await reload()
    }

    /// Turns this device's reminders on or off.
    func turnReminders(on isOn: Bool) async {
        await reminders.turn(on: isOn)
        await reload()
    }

    func confirmCharge(_ id: Charge.ID) async throws {
        try await core.confirmCharge(id)
        await reload()
    }
}
