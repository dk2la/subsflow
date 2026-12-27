/// Where the core keeps Charges.
public protocol ChargeStorage: Sendable {
    /// Every Charge, in any order.
    func charges() async throws -> [Charge]

    /// Saves a Charge, replacing any earlier one with the same id.
    func save(_ charge: Charge) async throws

    /// Deletes the Charges with these ids. Ids that aren't there are ignored.
    func deleteCharges(_ ids: Set<Charge.ID>) async throws
}
