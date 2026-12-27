import Foundation
import Observation
import SubsflowCore

/// The connected Mailboxes, their Scans, and what waits for review. Part of `Library`.
@Observable
final class Scans {
    enum Activity {
        /// Another Mailbox is being Scanned first.
        case waiting
        /// Nil until the emails are counted.
        case scanning(ScanProgress?)
    }

    struct Problem {
        let text: String
        /// The password, key or sign-in was refused or is missing, so waiting won't help.
        let needsOwner: Bool
        /// Nobody asked for the Scan, so this is said quietly.
        let isAutomatic: Bool

        init(_ error: any Error, isAutomatic: Bool) {
            self.isAutomatic = isAutomatic
            text = error.localizedDescription
            needsOwner = if case MailboxError.signInRefused = error { true } else { false }
        }
    }

    private(set) var mailboxes: [ConnectedMailbox] = []
    private(set) var findings: [Finding] = []
    private(set) var unreadable: [UnreadableReceipt] = []
    /// Why Receipts can't be read now, such as Apple Intelligence still being prepared.
    private(set) var readerProblem: String?
    /// What each Mailbox is doing, by address. Those that do nothing are missing.
    private(set) var activity: [ConnectedMailbox.ID: Activity] = [:]
    /// Why the last Scan of each Mailbox stopped, by address.
    private(set) var problems: [ConnectedMailbox.ID: Problem] = [:]
    /// Access that is no longer used but couldn't be given up, until the owner has seen it.
    private(set) var leftovers: [LeftoverAccess] = []
    /// Whether this device has a Composio key.
    private(set) var hasComposioKey = false
    /// Why the Composio key can't be looked up.
    private(set) var composioKeyProblem: String?
    /// Loads everything on screen again after a change.
    @ObservationIgnored var changed: () async -> Void = {}
    /// Told when the next Scan in the background should be, or nil for none.
    @ObservationIgnored var nextBackgroundScanChanged: (Date?) async -> Void = { _ in }
    /// Lets the Scans that `startDue` started go on for a moment after the owner leaves the app.
    @ObservationIgnored var keepRunning: (Scans) -> Void = { _ in }
    private struct Run {
        let id = UUID()
        let isAutomatic: Bool
        var task: Task<Void, Never>?
    }
    /// The Scan of each Mailbox, waiting ones included.
    @ObservationIgnored private var runs: [ConnectedMailbox.ID: Run] = [:]
    @ObservationIgnored private var lastTask: Task<Void, Never>?
    @ObservationIgnored private(set) var core: Subsflow

    init(core: Subsflow) { self.core = core }

    /// Goes on with another core on the same data.
    func use(_ core: Subsflow) { self.core = core }

    /// How many Findings and unreadable Receipts wait for the owner.
    var reviewCount: Int { findings.count + unreadable.count }

    func reload() async throws {
        (mailboxes, findings, unreadable) = (
            try await core.mailboxes(), try await core.findings(), try await core.unreadableReceipts()
        )
        do {
            (hasComposioKey, composioKeyProblem) = (try await core.hasComposioKey(), nil)
        } catch {
            (hasComposioKey, composioKeyProblem) = (false, error.localizedDescription)
        }
        do {
            try await core.checkReader()
            readerProblem = nil
        } catch {
            readerProblem = error.localizedDescription
        }
    }

    // MARK: Mailboxes

    /// Returns the address the Mailbox is listed under.
    func connect(_ address: String, appPassword: Secret) async throws -> ConnectedMailbox.ID {
        await finish(try await core.connect(address, appPassword: appPassword))
    }

    /// Returns the address the Mailbox is listed under. Cancel the task to stop waiting for the owner.
    /// - Parameter key: nil to use the Composio key there is.
    func connectThroughComposio(
        _ address: String, key: Secret?, openSignIn: @Sendable (URL) async throws -> Void
    ) async throws -> ConnectedMailbox.ID {
        await finish(try await core.connectThroughComposio(address, key: key, openSignIn: openSignIn))
    }

    private func finish(_ change: MailboxChange) async -> ConnectedMailbox.ID {
        problems[change.mailbox.id] = nil
        leftovers += change.leftovers
        await changed()
        return change.mailbox.id
    }

    func disconnect(_ address: ConnectedMailbox.ID) async throws {
        stop(address)
        leftovers += try await core.disconnect(address)
        problems[address] = nil
        await changed()
    }

    func dismiss(_ leftover: LeftoverAccess) { leftovers.removeAll { $0 == leftover } }

    // MARK: The Composio key

    func saveComposioKey(_ key: Secret) async throws {
        try await core.saveComposioKey(key)
        await changed()
    }

    func removeComposioKey() async throws {
        try await core.removeComposioKey()
        await changed()
    }

    // MARK: Scans

    /// Scans a Mailbox after any others that are waiting, so that they don't compete for the reader. What the owner asks
    /// for takes the place of an automatic Scan.
    /// - Parameter range: nil for everything since the last Scan.
    func start(_ address: ConnectedMailbox.ID, _ range: ScanRange? = nil, isAutomatic: Bool = false) {
        if let run = runs[address] {
            guard run.isAutomatic, !isAutomatic else { return }
            run.task?.cancel()
        }
        activity[address] = .waiting
        // An automatic Scan leaves it until it knows better.
        if !isAutomatic { problems[address] = nil }
        var run = Run(isAutomatic: isAutomatic)
        let id = run.id
        let previous = lastTask
        let task = Task {
            await previous?.value
            let connection = mailboxes.first { $0.id == address }?.connection
            do {
                try Task.checkCancellation()
                activity[address] = .scanning(nil)
                try await core.scan(address, range, isAutomatic: isAutomatic) { progress in
                    Task { @MainActor in self.show(progress, for: address, id) }
                }
                if runs[address]?.id == id { problems[address] = nil }
            } catch {
                // Stopped by the owner, however the connection reported it.
                // Or the owner switched the connection meanwhile, which ends the old one.
                let hasSwitched = connection != mailboxes.first { $0.id == address }?.connection
                if !Task.isCancelled, !hasSwitched { problems[address] = Problem(error, isAutomatic: isAutomatic) }
            }
            // Unless another Scan took its place.
            if runs[address]?.id == id {
                activity[address] = nil
                runs[address] = nil
            }
            await changed()
            await askForBackgroundTime()
        }
        run.task = task
        runs[address] = run
        lastTask = task
    }

    /// Stops a Scan because the owner asks. What was read so far is kept.
    func stop(_ address: ConnectedMailbox.ID) {
        core.postponeAutomaticScan(of: address)
        runs[address]?.task?.cancel()
    }

    /// Starts the Scans that are due without the owner asking, and doesn't wait for them.
    func startDue() async {
        await startAutomatic()
        if !automaticTasks.isEmpty { keepRunning(self) }
    }

    private func startAutomatic() async {
        // If the data can't be read, the list already says so.
        for mailbox in (try? await core.mailboxesDueForScan()) ?? [] { start(mailbox.id, isAutomatic: true) }
    }

    private var automaticTasks: [Task<Void, Never>] { runs.values.filter(\.isAutomatic).compactMap(\.task) }

    /// Returns when no automatic Scan is running or waiting.
    func automaticScansEnded() async { while let task = automaticTasks.first { await task.value } }

    /// Runs the Scans that are due, and returns when they have ended. Cancel the task to stop them; what was read so far
    /// is kept.
    func runDue() async {
        await startAutomatic()
        let tasks = runs.values.compactMap(\.task)
        await withTaskCancellationHandler {
            for task in tasks { await task.value }
        } onCancel: {
            for task in tasks { task.cancel() }
        }
    }

    /// Stops the Scans nobody asked for. They carry on the next time.
    func interruptAutomatic() { for task in automaticTasks { task.cancel() } }

    func askForBackgroundTime() async {
        do { await nextBackgroundScanChanged(try await core.nextBackgroundScan()) } catch {
            // The time asked for before still stands.
        }
    }

    private func show(_ progress: ScanProgress, for address: ConnectedMailbox.ID, _ run: UUID) {
        // It can arrive after the Scan has ended.
        if runs[address]?.id == run, case .scanning = activity[address] { activity[address] = .scanning(progress) }
    }

    // MARK: Findings

    func details(of finding: Finding) -> FindingDetails { core.details(of: finding) }

    /// - Parameters:
    ///   - finding: as the owner saw it.
    ///   - day: the day of the newest Receipt's Charge. Nil if it is for none.
    func confirm(
        _ finding: Finding, as details: SubscriptionDetails, state: SubscriptionState, chargedOn day: CalendarDay?
    ) async throws {
        try await core.confirm(finding.id, as: details, state: state, chargedOn: day, seen: finding)
        await changed()
    }

    /// - Parameter amount: what the newest Receipt is for. Nil if it doesn't say.
    func confirm(
        _ finding: Finding, as details: UsageBasedServiceDetails, amount: Money?, chargedOn day: CalendarDay?
    ) async throws {
        try await core.confirm(finding.id, as: details, amount: amount, chargedOn: day, seen: finding)
        await changed()
    }
}
