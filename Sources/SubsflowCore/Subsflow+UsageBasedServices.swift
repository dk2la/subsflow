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

    /// Changes the details of a tracked Usage-based Service.
    /// - Parameter original: the details the owner started from. What they left as it was isn't changed, even if it is
    ///   something else by now.
    public func edit(
        _ id: UsageBasedService.ID, _ details: UsageBasedServiceDetails, from original: UsageBasedServiceDetails? = nil
    ) async throws {
        let details = try details.checked()
        let change = Mutex<(before: UsageBasedServiceDetails, after: UsageBasedServiceDetails)?>(nil)
        let found = try await storage.updateUsageBasedService(id) { service in
            let before = service.details
            if details.name != original?.name { service.details.name = details.name }
            if details.category != original?.category { service.details.category = details.category }
            change.withLock { [after = service.details] in $0 = (before, after) }
        }
        guard found, let (before, details) = change.withLock({ $0 }) else { throw UsageBasedServiceError.notFound }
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
