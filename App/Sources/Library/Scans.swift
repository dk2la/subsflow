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

    private(set) var mailboxes: [ConnectedMailbox] = []
    private(set) var findings: [Finding] = []
    private(set) var unreadable: [UnreadableReceipt] = []
    /// Why Receipts can't be read now, such as Apple Intelligence still being prepared.
    private(set) var readerProblem: String?
    /// What each Mailbox is doing, by address. Those that do nothing are missing.
    private(set) var activity: [ConnectedMailbox.ID: Activity] = [:]
    /// Why the last Scan of each Mailbox stopped, by address.
    private(set) var problems: [ConnectedMailbox.ID: String] = [:]
    /// Loads everything on screen again after a change.
    @ObservationIgnored var changed: () async -> Void = {}
    @ObservationIgnored private var tasks: [ConnectedMailbox.ID: Task<Void, Never>] = [:]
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
            try await core.checkReader()
            readerProblem = nil
        } catch {
            readerProblem = error.localizedDescription
        }
    }

    // MARK: Mailboxes

    /// Returns the address the Mailbox is listed under.
    func connect(_ address: String, appPassword: Secret) async throws -> ConnectedMailbox.ID {
        let mailbox = try await core.connect(address, appPassword: appPassword)
        problems[mailbox.id] = nil
        await changed()
        return mailbox.id
    }

    func disconnect(_ address: ConnectedMailbox.ID) async throws {
        stop(address)
        try await core.disconnect(address)
        problems[address] = nil
        await changed()
    }

    // MARK: Scans

    /// Scans a Mailbox after any others that are waiting, so that they don't compete for the reader.
    /// - Parameter range: nil for everything since the last Scan.
    func start(_ address: ConnectedMailbox.ID, _ range: ScanRange? = nil) {
        guard activity[address] == nil else { return }
        activity[address] = .waiting
        problems[address] = nil
        let previous = lastTask
        let task = Task {
            await previous?.value
            do {
                try Task.checkCancellation()
                activity[address] = .scanning(nil)
                try await core.scan(address, range) { progress in
                    Task { @MainActor in self.show(progress, for: address) }
                }
            } catch {
                // Stopped by the owner, however the connection reported it.
                if !Task.isCancelled { problems[address] = error.localizedDescription }
            }
            activity[address] = nil
            tasks[address] = nil
            await changed()
        }
        tasks[address] = task
        lastTask = task
    }

    /// What was read so far is kept.
    func stop(_ address: ConnectedMailbox.ID) { tasks[address]?.cancel() }

    private func show(_ progress: ScanProgress, for address: ConnectedMailbox.ID) {
        // It can arrive after the Scan has ended.
        if case .scanning = activity[address] { activity[address] = .scanning(progress) }
    }

    // MARK: Findings

    func details(of finding: Finding) -> FindingDetails { core.details(of: finding) }

    func confirm(_ id: Finding.ID, as details: SubscriptionDetails, state: SubscriptionState) async throws {
        try await core.confirm(id, as: details, state: state)
        await changed()
    }

    /// - Parameter amount: what the newest Receipt is for. Nil if it doesn't say.
    func confirm(_ id: Finding.ID, as details: UsageBasedServiceDetails, amount: Money?) async throws {
        try await core.confirm(id, as: details, amount: amount)
        await changed()
    }
}
