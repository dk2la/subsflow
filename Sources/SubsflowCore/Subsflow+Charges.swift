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
        // It stays with the Subscription it was taken for, even if that was merged into this one.
        let owner = UUID(uuidString: String(id.prefix { $0 != "/" })) ?? charge.itemID
        // With the amount and day the owner saw. A saved one may have another, from before a Receipt was found.
        let saved = try await storage.charges().first { $0.id == id }
        try await storage.save(
            Charge(id: id, itemID: owner, day: charge.day, amount: charge.amount, status: .confirmed))
        await recordConfirmation(of: charge) {
            // An earlier version of the app saved expected ones, and some follow from nothing else.
            if let saved { try await $0.storage.save(saved) } else { try await $0.storage.deleteCharges([id]) }
        }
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
