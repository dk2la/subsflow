import Foundation
import Observation
import SubsflowCore

/// Keeps the reminders waiting on this device the same as the ones the core says are due.
@Observable
final class Reminders {
    /// Whether this device shows reminders. Other devices have their own setting.
    private(set) var isOn: Bool
    /// Whether the system lets the app show them. Nil if the owner hasn't been asked.
    private(set) var isAllowed: Bool?
    /// Every reminder still to come, whether or not this device shows it.
    private(set) var upcoming: [Reminder] = []
    /// Why they couldn't be updated.
    private(set) var problem: String?

    private let core: Subsflow
    private let centre: any ReminderCentre
    private let settings: UserDefaults
    @ObservationIgnored private var needsUpdate = false
    @ObservationIgnored private var isUpdating = false

    private static let isOnKey = "remindersAreOn"

    init(core: Subsflow, centre: any ReminderCentre, settings: UserDefaults, isOnByDefault: Bool) {
        self.core = core
        self.centre = centre
        self.settings = settings
        isOn = settings.object(forKey: Self.isOnKey) as? Bool ?? isOnByDefault
    }

    func turn(on: Bool) async {
        isOn = on
        settings.set(on, forKey: Self.isOnKey)
        if on, await centre.isAllowed() == nil { _ = await centre.askToAllow() }
        await refresh()
    }

    /// Needed after any change to a Subscription, on a new day, and when the owner may have changed what the
    /// system allows.
    func refresh() async {
        needsUpdate = true
        // One at a time, so that an earlier update never overwrites a later one.
        guard !isUpdating else { return }
        isUpdating = true
        defer { isUpdating = false }
        while needsUpdate {
            needsUpdate = false
            await update()
        }
    }

    private func update() async {
        do {
            upcoming = try await core.reminders(limit: .max)
            let due = isOn ? try await core.reminders(limit: centre.limit) : []
            isAllowed = await centre.isAllowed()
            // Asks only once there is something to remind the owner of.
            if isAllowed == nil, !due.isEmpty { isAllowed = await centre.askToAllow() }
            try await centre.replaceAll(with: isAllowed == true ? due : [])
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}

extension Reminders {
    /// On by default on the iPhone, and off on the Mac.
    static func forThisDevice(core: Subsflow, openLink: @escaping (URL) -> Void) -> Reminders {
        #if os(macOS)
        let isOnByDefault = false
        #else
        let isOnByDefault = true
        #endif
        #if DEBUG
        let centre = DebugReminderCentre(permission: ProcessInfo.processInfo.environment["SUBSFLOW_NOTIFICATIONS"])
        let settings = UserDefaults(suiteName: "subsflow-debug") ?? .standard
        #else
        let centre = SystemReminderCentre(openLink: openLink)
        let settings = UserDefaults.standard
        #endif
        return Reminders(core: core, centre: centre, settings: settings, isOnByDefault: isOnByDefault)
    }
}
