import Foundation
import OSLog

#if os(iOS)
import BackgroundTasks
import UIKit

/// Asks iOS for time in the background. When to Scan is decided in the core; iOS decides whether and when it really
/// happens, and `SubsflowApp` then runs the Scans.
final class BackgroundTime {
    /// A few seconds, which is enough for the few emails of a day.
    nonisolated static let refreshID = (Bundle.main.bundleIdentifier ?? "") + ".refresh"
    /// Minutes, for when there is more to read. iOS mostly gives them at night.
    nonisolated static let scanID = (Bundle.main.bundleIdentifier ?? "") + ".scan"

    /// Whether the owner can't see the app.
    static var isInBackground: Bool { UIApplication.shared.applicationState == .background }

    /// Not used here: iOS starts the Scans through the scene.
    var scan: () async -> Void = {}

    /// Asks for time from then on, in place of what was asked for before. Nil asks for none.
    func request(_ date: Date?) async { await Self.submit(date) }

    /// Away from the main thread, where submitting can take long.
    @concurrent private nonisolated static func submit(_ date: Date?) async {
        guard let date else {
            for id in [refreshID, scanID] { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id) }
            return
        }
        let refresh = BGAppRefreshTaskRequest(identifier: refreshID)
        let scan = BGProcessingTaskRequest(identifier: scanID)
        scan.requiresNetworkConnectivity = true
        for request in [refresh, scan] {
            request.earliestBeginDate = date
            do { try await BGTaskScheduler.shared.submitTaskRequest(request) } catch {
                // Such as when the owner has turned off Background App Refresh. Scans then run when the app opens.
                Logger().info("No time in the background: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Lets automatic Scans that started while the app was open finish after the owner leaves it. When iOS allows no
    /// more, they stop, and carry on the next time.
    func finishInBackground(_ scans: Scans) {
        guard !isFinishing else { return }
        isFinishing = true
        var id = UIBackgroundTaskIdentifier.invalid
        func end() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
        id = UIApplication.shared.beginBackgroundTask(withName: "Scan") {
            scans.interruptAutomatic()
            end()
        }
        Task {
            await scans.automaticScansEnded()
            isFinishing = false
            end()
        }
    }
    private var isFinishing = false
}

#else

/// Has macOS start Scans in the background, at a moment that suits it, while the app is running. It doesn't need a
/// window for that. When to Scan is decided in the core.
final class BackgroundTime {
    static let isInBackground = false

    /// Runs the Scans that are due.
    var scan: () async -> Void = {}
    /// At first in the past, because the data may not be open yet.
    private var next: Date? = .distantPast
    private let activity = NSBackgroundActivityScheduler(
        identifier: (Bundle.main.bundleIdentifier ?? "Subsflow") + ".scan")

    init() {
        // More often than there is something to do, so that a failed Scan is tried again the same day.
        activity.repeats = true
        activity.interval = 60 * 60
        activity.schedule { [weak self] done in
            Task { @MainActor in
                await self?.scanIfWanted()
                done(.finished)
            }
        }
    }

    /// Scans from then on. Nil means that there is nothing to Scan.
    func request(_ date: Date?) async { next = date }

    /// Nothing is needed on the Mac, where the app goes on.
    func finishInBackground(_ scans: Scans) {}

    private func scanIfWanted() async {
        guard let next, next <= Date() else { return }
        let scans = Task { await scan() }
        // The system may want the Mac's power for something else, or save it.
        let watch = Task {
            while !Task.isCancelled {
                if activity.shouldDefer { scans.cancel() }
                try? await Task.sleep(for: .seconds(5))
            }
        }
        await scans.value
        watch.cancel()
    }
}
#endif
