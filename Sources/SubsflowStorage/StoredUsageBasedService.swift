import Foundation
import SubsflowCore
import SwiftData

/// A Usage-based Service as it is stored. Released property names and meanings must not change, because CloudKit
/// only allows adding to them.
@Model
final class StoredUsageBasedService: SyncedRecord, StoresSources {
    var id = UUID()
    var writer = ""
    var saved = Date.distantPast
    var removed = false
    var name = ""
    var category = ""
    /// Both empty if the owner entered it by hand.
    var sourceMailbox = ""
    var sourceFinding = ""
    var sourceCorrection = Data()
    var sourceDismissedUntil: Date?
    var otherSources = Data()

    init(id: UUID) { self.id = id }

    var key: UUID { id }

    /// Nil if the record can't be understood, such as one saved by a newer version of the app.
    var service: UsageBasedService? {
        guard let category = SubsflowCore.Category(rawValue: category) else { return nil }
        var service = UsageBasedService(id: id, details: UsageBasedServiceDetails(name: name, category: category))
        service.sources = sources
        return service
    }

    func update(from service: UsageBasedService) {
        name = service.details.name
        category = service.details.category.rawValue
        sources = service.sources
    }
}

extension SwiftDataStorage {
    public func usageBasedServices() throws -> [UsageBasedService] {
        try current(StoredUsageBasedService.self).compactMap(\.service)
    }

    public func save(_ service: UsageBasedService) throws {
        try write { try put(service, among: records(ofService: service.id)) }
    }

    public func updateUsageBasedService(
        _ id: UsageBasedService.ID, _ change: @Sendable (inout UsageBasedService) -> Void
    ) throws -> Bool {
        let records = try records(ofService: id)
        guard var service = records.current?.service else { return false }
        change(&service)
        try write { try put(service, among: records) }
        return true
    }

    public func deleteUsageBasedService(_ id: UsageBasedService.ID) throws -> Bool {
        let records = try records(ofService: id)
        guard records.current != nil else { return false }
        try write { try put(among: records, new: StoredUsageBasedService(id: id)) { $0.removed = true } }
        return true
    }

    /// Call it inside `write`.
    private func put(_ service: UsageBasedService, among records: [StoredUsageBasedService]) throws {
        try put(among: records, new: StoredUsageBasedService(id: service.id)) { $0.update(from: service) }
    }

    private func records(ofService id: UUID) throws -> [StoredUsageBasedService] {
        try records(#Predicate { $0.id == id })
    }
}
