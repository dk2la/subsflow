import Foundation

extension Subsflow {
    /// Every Charge up to today, with an expected one for each renewal that passed without evidence.
    public func charges() async throws -> ChargeHistory {
        try await catchUp()
        return ChargeHistory(try await storage.charges())
    }

    /// Records that the owner knows a Charge was taken.
    public func confirmCharge(_ id: Charge.ID) async throws {
        let found = try await storage.updateCharge(id) { $0.status = .confirmed }
        guard found else { throw ChargeError.notFound }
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
