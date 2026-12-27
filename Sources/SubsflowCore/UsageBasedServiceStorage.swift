/// Where the core keeps tracked Usage-based Services.
public protocol UsageBasedServiceStorage: Sendable {
    /// Every Usage-based Service, in any order.
    func usageBasedServices() async throws -> [UsageBasedService]

    /// Saves a Usage-based Service, replacing any earlier one with the same id.
    func save(_ service: UsageBasedService) async throws

    /// Changes a Usage-based Service in one step. False if there is none with this id.
    func updateUsageBasedService(
        _ id: UsageBasedService.ID, _ change: @Sendable (inout UsageBasedService) -> Void
    ) async throws -> Bool

    /// Deletes a Usage-based Service. False if there is none with this id.
    func deleteUsageBasedService(_ id: UsageBasedService.ID) async throws -> Bool
}
