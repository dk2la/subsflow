import Foundation

// Scans the owner didn't ask for. The rules are here; the app only asks the system for time, and Scans what is due.

extension Subsflow {
    /// Enough to avoid Scanning again whenever the owner comes back to the app. A Scan on another device counts too.
    private static let gapAfterScan: TimeInterval = 60 * 60
    private static let timeBetweenBackgroundScans: TimeInterval = 24 * 60 * 60

    /// The Mailboxes to Scan now without the owner asking, longest waiting first.
    ///
    /// One that was never Scanned isn't among them, because the owner chooses the time range of the first Scan.
    public func mailboxesDueForScan() async throws -> [ConnectedMailbox] {
        let now = now()
        return try await mailboxes()
            .filter { mailbox in
                guard let lastScan = mailbox.lastScan else { return false }
                // One in the future means that a clock was wrong.
                let isRecent = lastScan <= now && now < lastScan + Self.gapAfterScan
                return !isRecent && !scanActivity.isRunning(mailbox.id)
                    && scanActivity.earliestRetry(of: mailbox.id, now: now) <= now
            }
            .sorted { ($0.lastScan ?? now, $0.address) < ($1.lastScan ?? now, $1.address) }
    }

    /// When the next Scan in the background should be, about a day after the last one. It is in the past if a Scan is
    /// overdue. Nil if there is nothing to Scan.
    public func nextBackgroundScan() async throws -> Date? {
        let now = now()
        return try await mailboxes()
            .compactMap { mailbox in
                mailbox.lastScan.map {
                    max(min($0, now) + Self.timeBetweenBackgroundScans, scanActivity.earliestRetry(of: mailbox.id, now: now))
                }
            }
            .min()
    }

    /// Leaves a Mailbox alone for a while, because the owner stopped its Scan. A Scan that fails does this by itself.
    public func postponeAutomaticScan(of address: ConnectedMailbox.ID) {
        scanActivity.postpone(address, now: now())
    }
}
