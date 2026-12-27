import Foundation
import Synchronization

extension Subsflow {
    /// Every Charge up to today, with an expected one for each renewal that passed without evidence.
    public func charges() async throws -> ChargeHistory {
        // In this order, so that a renewal saved in between is in at least one of the two.
        let expected = try await caughtUp().charges
        let saved = try await storage.charges()
        let ids = Set(saved.map(\.id))
        return ChargeHistory(saved + expected.filter { !ids.contains($0.id) })
    }

    /// Records that the owner knows a Charge was taken.
    public func confirmCharge(_ id: Charge.ID) async throws {
        let before = Mutex<Charge?>(nil)
        let isSaved = try await storage.updateCharge(id) { charge in
            before.withLock { $0 = charge }
            charge.status = .confirmed
        }
        if isSaved, let charge = before.withLock({ $0 }) {
            guard charge.status != .confirmed else { return }
            await recordConfirmation(of: charge) { core in
                guard try await core.storage.updateCharge(id, { $0.status = .expected }) else {
                    throw ChargeError.notFound
                }
            }
            return
        }
        guard var charge = try await caughtUp().charges.first(where: { $0.id == id }) else {
            throw ChargeError.notFound
        }
        charge.status = .confirmed
        try await storage.save(charge)
        // It wasn't saved before, because it follows from the renewal date.
        await recordConfirmation(of: charge) { try await $0.storage.deleteCharges([id]) }
    }
}

extension Subsflow {
    private func recordConfirmation(
        of charge: Charge, undo: @escaping @Sendable (Subsflow) async throws -> Void
    ) async {
        await record(UndoableChange(.confirmedCharge, [charge.itemID]), undo: undo)
    }
}

public enum ChargeError: Error, Equatable {
    case notFound
    case invalid(Set<ChargeDetails.Problem>)
}

extension ChargeError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notFound: "This Charge no longer exists."
        case .invalid: "The amount or the date can't be right."
        }
    }
}
