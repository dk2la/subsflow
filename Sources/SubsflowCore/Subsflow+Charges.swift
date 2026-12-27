import Foundation

extension Subsflow {
    /// Every Charge up to today, with a confirmed one for each Receipt and an expected one for each
    /// renewal that passed without evidence.
    public func charges() async throws -> ChargeHistory {
        ChargeHistory(try await reconciled().charges)
    }

    /// Records that the owner knows a Charge was taken.
    public func confirmCharge(_ id: Charge.ID) async throws {
        if try await storage.updateCharge(id, { $0.status = .confirmed }) { return }
        guard var charge = try await reconciled().charges.first(where: { $0.id == id }) else {
            throw ChargeError.notFound
        }
        charge.status = .confirmed
        try await storage.save(charge)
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
