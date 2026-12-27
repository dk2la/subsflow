import Foundation
import Synchronization

extension Subsflow {
    /// Every tracked Usage-based Service. Their Charges are in `charges()`.
    public func usageBasedServices() async throws -> UsageBasedServiceList {
        UsageBasedServiceList(try await storage.usageBasedServices())
    }

    /// Starts tracking a Usage-based Service.
    @discardableResult
    public func add(_ details: UsageBasedServiceDetails) async throws -> UsageBasedService {
        let service = UsageBasedService(details: try details.checked())
        try await storage.save(service)
        await record(UndoableChange(.added, [service.id])) { try await $0.deleteUsageBasedService(service.id) }
        return service
    }

    /// Replaces the details of a tracked Usage-based Service.
    public func edit(_ id: UsageBasedService.ID, _ details: UsageBasedServiceDetails) async throws {
        let details = try details.checked()
        let before = Mutex<UsageBasedServiceDetails?>(nil)
        let found = try await storage.updateUsageBasedService(id) { service in
            before.withLock { $0 = service.details }
            service.details = details
        }
        guard found, let before = before.withLock({ $0 }) else { throw UsageBasedServiceError.notFound }
        guard before != details else { return }
        await record(UndoableChange(.edited, [id])) { core in
            // What was changed since, such as on another device, stays.
            let found = try await core.storage.updateUsageBasedService(id) {
                if $0.details.name == details.name { $0.details.name = before.name }
                if $0.details.category == details.category { $0.details.category = before.category }
            }
            guard found else { throw UsageBasedServiceError.notFound }
        }
    }

    /// Adds a Charge the owner entered for a Usage-based Service. It is confirmed, and always a new one, even if
    /// an equal one is already there.
    @discardableResult
    public func addCharge(_ details: ChargeDetails, to id: UsageBasedService.ID) async throws -> Charge {
        let problems = details.problems(today: today)
        guard problems.isEmpty else { throw ChargeError.invalid(problems) }
        guard try await storage.usageBasedServices().contains(where: { $0.id == id }) else {
            throw UsageBasedServiceError.notFound
        }
        let charge = Charge(
            id: UUID().uuidString, itemID: id, day: details.day, amount: details.amount, status: .confirmed)
        try await storage.save(charge)
        await record(UndoableChange(.addedCharge, [id])) { try await $0.storage.deleteCharges([charge.id]) }
        return charge
    }
}
