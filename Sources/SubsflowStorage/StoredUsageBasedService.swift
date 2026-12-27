import Foundation
import SubsflowCore
import SwiftData

/// A Usage-based Service as it is stored. Released property names and meanings must not change, because CloudKit
/// only allows adding to them.
@Model
final class StoredUsageBasedService {
    var id = UUID()
    /// When it was last saved. The latest of several records for one Usage-based Service wins.
    var saved = Date.distantPast
    var name = ""
    var category = ""
    /// Both empty if the owner entered it by hand.
    var sourceMailbox = ""
    var sourceFinding = ""

    init(id: UUID) { self.id = id }

    /// Nil if the record can't be understood, such as one saved by a newer version of the app.
    var service: UsageBasedService? {
        guard let category = SubsflowCore.Category(rawValue: category) else { return nil }
        return UsageBasedService(
            id: id, details: UsageBasedServiceDetails(name: name, category: category),
            source: ItemSource(storedMailbox: sourceMailbox, finding: sourceFinding))
    }

    func update(from service: UsageBasedService) {
        saved = Date()
        name = service.details.name
        category = service.details.category.rawValue
        sourceMailbox = service.source?.mailbox ?? ""
        sourceFinding = service.source?.findingID ?? ""
    }
}

extension SwiftDataStorage {
    public func usageBasedServices() throws -> [UsageBasedService] {
        let newestFirst = FetchDescriptor<StoredUsageBasedService>(
            sortBy: [SortDescriptor(\.saved, order: .reverse)])
        var seen = Set<UUID>()
        return try modelContext.fetch(newestFirst).filter { seen.insert($0.id).inserted }.compactMap(\.service)
    }

    public func save(_ service: UsageBasedService) throws {
        try write {
            let records = try records(ofService: service.id)
            let record = records.first ?? StoredUsageBasedService(id: service.id)
            if records.isEmpty { modelContext.insert(record) }
            record.update(from: service)
            records.dropFirst().forEach(modelContext.delete)
        }
    }

    public func updateUsageBasedService(
        _ id: UsageBasedService.ID, _ change: @Sendable (inout UsageBasedService) -> Void
    ) throws -> Bool {
        guard var service = try records(ofService: id).first?.service else { return false }
        change(&service)
        try save(service)
        return true
    }

    /// Newest first.
    private func records(ofService id: UUID) throws -> [StoredUsageBasedService] {
        try modelContext.fetch(
            FetchDescriptor(predicate: #Predicate { $0.id == id }, sortBy: [SortDescriptor(\.saved, order: .reverse)]))
    }
}
