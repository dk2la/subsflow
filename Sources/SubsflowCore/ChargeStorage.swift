/// Where the core keeps Charges.
public protocol ChargeStorage: Sendable {
    /// Every Charge, in any order.
    func charges() async throws -> [Charge]

    /// Saves a Charge, replacing any earlier one with the same id.
    func save(_ charge: Charge) async throws

    /// Changes a Charge in one step. False if there is none with this id.
    func updateCharge(_ id: Charge.ID, _ change: @Sendable (inout Charge) -> Void) async throws -> Bool

    /// Deletes the Charges with these ids. Ids that aren't there are ignored.
    func deleteCharges(_ ids: Set<Charge.ID>) async throws
}
