import Foundation
import Synchronization

/// Which Mailboxes are being Scanned, and which had a Scan that failed. Kept only while the app is open.
final class ScanActivity: Sendable {
    /// Short, because what went wrong may have passed, such as a missing connection.
    private static let gapAfterFailure: TimeInterval = 15 * 60

    private struct State {
        var running: Set<String> = []
        var failures: [String: Date] = [:]
    }

    private let state = Mutex(State())

    func isRunning(_ address: ConnectedMailbox.ID) -> Bool { state.withLock { $0.running.contains(address) } }

    /// False if the Mailbox is being Scanned already.
    func begin(_ address: ConnectedMailbox.ID) -> Bool { state.withLock { $0.running.insert(address).inserted } }

    func end(_ address: ConnectedMailbox.ID) { state.withLock { _ = $0.running.remove(address) } }

    func postpone(_ address: ConnectedMailbox.ID, now: Date) { state.withLock { $0.failures[address] = now } }

    func forgetFailure(of address: ConnectedMailbox.ID) { state.withLock { $0.failures[address] = nil } }

    /// In the past if nothing stands in the way.
    func earliestRetry(of address: ConnectedMailbox.ID, now: Date) -> Date {
        // A failure in the future means that the clock was wrong.
        guard let failure = state.withLock({ $0.failures[address] }), failure <= now else { return .distantPast }
        return failure + Self.gapAfterFailure
    }
}
