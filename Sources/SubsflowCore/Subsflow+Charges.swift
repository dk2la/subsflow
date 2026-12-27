import Foundation

extension Subsflow {
    /// Every Charge up to today, with a confirmed one for each Receipt and an expected one for each
    /// renewal that passed without evidence.
    public func charges() async throws -> ChargeHistory {
        ChargeHistory(try await reconciled().charges)
    }

    /// Records that the owner knows a Charge was taken.
    public func confirmCharge(_ id: Charge.ID) async throws {
        guard let charge = try await reconciled().charges.first(where: { $0.id == id }) else {
            throw ChargeError.notFound
        }
        // A Receipt may have confirmed it already.
        guard charge.status != .confirmed else { return }
        if try await storage.updateCharge(id, { $0.status = .confirmed }) {
            await recordConfirmation(of: charge) { core in
                guard try await core.storage.updateCharge(id, { $0.status = .expected }) else {
                    throw ChargeError.notFound
                }
            }
            return
        }
        // It stays with the Subscription it was taken for, even if that was merged into this one.
        let owner = UUID(uuidString: String(id.prefix { $0 != "/" })) ?? charge.itemID
        try await storage.save(
            Charge(id: id, itemID: owner, day: charge.day, amount: charge.amount, status: .confirmed))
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
