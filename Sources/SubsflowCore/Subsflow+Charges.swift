import Foundation
import Synchronization

extension Subsflow {
    /// Every Charge up to today, with an expected one for each renewal that passed without evidence.
    public func charges() async throws -> ChargeHistory {
        try await catchUp()
        return ChargeHistory(try await storage.charges())
    }

    /// Records that the owner knows a Charge was taken.
    public func confirmCharge(_ id: Charge.ID) async throws {
        let earlier = Mutex<Charge?>(nil)
        let found = try await storage.updateCharge(id) { charge in
            earlier.withLock { $0 = charge }
            charge.status = .confirmed
        }
        guard found, let earlier = earlier.withLock({ $0 }) else { throw ChargeError.notFound }
        guard earlier.status != .confirmed else { return }
        await record(UndoableChange(.confirmedCharge, [earlier.itemID])) { core in
            let found = try await core.storage.updateCharge(id) { $0.status = earlier.status }
            guard found else { throw ChargeError.notFound }
        }
    }
}

public enum ChargeError: Error, Equatable {
    case notFound
}

extension ChargeError: LocalizedError {
    public var errorDescription: String? { "This Charge no longer exists." }
}
