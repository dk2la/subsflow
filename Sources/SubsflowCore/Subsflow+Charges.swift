import Foundation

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
        if try await storage.updateCharge(id, { $0.status = .confirmed }) { return }
        guard var charge = try await caughtUp().charges.first(where: { $0.id == id }) else {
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
