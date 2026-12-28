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

    private let centre: any ReminderCentre
    private let settings: UserDefaults
    /// The core to ask next, while an update is still running.
    @ObservationIgnored private var waiting: Subsflow?
    @ObservationIgnored private var updating: Task<Void, Never>?

    private static let isOnKey = "remindersAreOn"

    init(centre: any ReminderCentre, settings: UserDefaults, isOnByDefault: Bool) {
        self.centre = centre
        self.settings = settings
        isOn = settings.object(forKey: Self.isOnKey) as? Bool ?? isOnByDefault
    }

    /// Saves the setting, and asks the owner to allow notifications if needed. Refresh afterwards.
    func turn(on: Bool) async {
        isOn = on
        settings.set(on, forKey: Self.isOnKey)
        if on, await centre.isAllowed() == nil { _ = await centre.askToAllow() }
    }

    /// Needed after any change to a Subscription, on this or another device, on a new day, and when the owner may have changed what the
    /// system allows.
    ///
    /// Returns once the reminders are up to date.
    func refresh(from core: Subsflow) async {
        waiting = core
        // One at a time, so that an earlier update never overwrites a later one.
        if updating == nil {
            updating = Task {
                while let core = waiting {
                    waiting = nil
                    await update(from: core)
                }
                updating = nil
            }
        }
        await updating?.value
    }

    private func update(from core: Subsflow) async {
        do {
            upcoming = try await core.reminders(limit: .max)
            let due = isOn ? try await core.reminders(limit: centre.limit) : []
            isAllowed = await centre.isAllowed()
            // Asks only once there is something to remind the owner of, and only while the owner is there to answer.
            if isAllowed == nil, !due.isEmpty, !BackgroundTime.isInBackground { isAllowed = await centre.askToAllow() }
            try await centre.replaceAll(with: isAllowed == true ? due : [])
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}

extension Reminders {
    /// On by default on the iPhone, and off on the Mac.
    static func forThisDevice(openLink: @escaping (URL) -> Void) -> Reminders {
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
        return Reminders(centre: centre, settings: settings, isOnByDefault: isOnByDefault)
    }
}
