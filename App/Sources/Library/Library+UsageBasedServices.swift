import SubsflowCore

extension Library {
    func add(_ details: UsageBasedServiceDetails) async throws -> UsageBasedService.ID {
        let id = try await core.add(details).id
        await reload()
        return id
    }

    /// - Parameter original: the details the owner started from.
    func edit(
        _ id: UsageBasedService.ID, _ details: UsageBasedServiceDetails, from original: UsageBasedServiceDetails
    ) async throws {
        try await core.edit(id, details, from: original)
        await reload()
    }

    func addCharge(_ details: ChargeDetails, to id: UsageBasedService.ID) async throws {
        try await core.addCharge(details, to: id)
        await reload()
    }

    /// What was spent on some Usage-based Services this month, one total per currency.
    func spentThisMonth(on services: [UsageBasedService]) -> [Money] {
        charges.spent(on: services.map(\.id), inMonthOf: today)
    }
}
