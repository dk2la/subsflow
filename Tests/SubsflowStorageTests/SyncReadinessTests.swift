import CoreData
import Foundation
import SubsflowCore
import SubsflowStorage
import SwiftData
import Testing

/// What syncing asks of the store itself.
@Suite final class SyncReadinessTests {
    private let folder = URL.temporaryDirectory.appending(path: "subsflow-tests-\(UUID().uuidString)")
    private var store: URL { folder.appending(path: "Subsflow.store") }

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// Otherwise the store wouldn't open once syncing is on. See Apple's "Creating a Core Data model for CloudKit".
    @Test func iCloudCanHoldEveryModel() throws {
        for entity in Schema(SwiftDataStorage.models).entities {
            #expect(entity.uniquenessConstraints.isEmpty, "\(entity.name) has a unique property")
            for attribute in entity.attributes {
                let isAllowed = attribute.isOptional || attribute.defaultValue != nil
                #expect(isAllowed, "\(entity.name).\(attribute.name) needs a default")
            }
            for relationship in entity.relationships {
                #expect(relationship.isOptional, "\(entity.name).\(relationship.name) must be optional")
            }
        }
    }

    /// Only extracted details may reach iCloud. Whoever adds a property here has checked that it is no password, key
    /// or email text.
    @Test func onlyKnownPropertiesSync() throws {
        let properties = Dictionary(
            uniqueKeysWithValues: Schema(SwiftDataStorage.models).entities.map { ($0.name, Set($0.attributes.map(\.name))) })
        let sync: Set = ["writer", "saved", "removed"]
        #expect(
            properties == [
                "StoredSubscription": sync.union([
                    "id", "name", "amount", "currency", "intervalCount", "intervalUnit", "nextRenewal",
                    "renewalDayOfMonth", "category", "state", "remindersAreOff", "trialReminderDays",
                    "renewalReminderDays", "cancellationLink", "sourceMailbox", "sourceFinding",
                    "sourceCorrection", "otherSources", "priceDecided", "renewalDecided", "stateDecided",
                    "mergedIDs", "mergedOn", "mergedCountsBoth", "mergedKept", "ownerChanges",
                    "sourceDismissedUntil",
                ]),
                "StoredUsageBasedService": sync.union([
                    "id", "name", "category", "sourceMailbox", "sourceFinding", "sourceCorrection",
                    "sourceDismissedUntil",
                ]),
                "StoredSeenNotice": sync.union(["id"]),
                "StoredCharge": sync.union(["id", "itemID", "day", "amount", "currency", "status"]),
                "StoredScannedEmail": sync.union(["mailbox", "emailID", "outcome", "confirmed"]),
                "StoredMailbox": sync.union(["address", "connection", "composioAccount"]),
                "StoredLastScan": sync.union(["address", "time"]),
                "StoredDismissedReceipt": sync.union(["mailbox", "emailID", "finding"]),
            ])
    }

    @Test func aStoreFromBeforeSyncingStillOpens() async throws {
        let id = UUID()
        try makeStoreFromBeforeSyncing(with: id)
        func open() throws -> Subsflow {
            let now = CalendarDay("2027-01-10")!.date
            return Subsflow(
                reader: CountingReader(), storage: try SwiftDataStorage(url: store), now: { now }, timeZone: { .gmt })
        }

        let old = try #require(try await open().subscriptions()[id])
        #expect(old.details.name == "Rent")
        #expect(old.details.price == Money(850, "EUR"))

        try await open().changeState(of: id, to: .cancelled)
        #expect(try await open().subscriptions().matching().map(\.state) == [.cancelled])
    }

    /// Usage-based Services could have several sources once.
    @Test func aStoreWithAPropertyThatIsGoneStillOpens() async throws {
        let current = NSManagedObjectModel.makeManagedObjectModel(for: SwiftDataStorage.models)!
        let model = current.copy() as! NSManagedObjectModel
        let gone = NSAttributeDescription()
        (gone.name, gone.attributeType, gone.defaultValue) = ("otherSources", .binaryDataAttributeType, Data())
        model.entitiesByName["StoredUsageBasedService"]!.properties.append(gone)
        let id = UUID()
        try makeStore(model, entity: "StoredUsageBasedService", [
            "id": id, "saved": Date(), "name": "Nimbus", "category": "work", "otherSources": Data("[]".utf8),
            "sourceMailbox": "owner@example.com", "sourceFinding": "nimbus|usageBased|owner@example.com",
        ])
        let service = try #require(try await SwiftDataStorage(url: store).usageBasedServices().first)
        #expect(service.id == id && service.details.name == "Nimbus" && service.mailboxes == ["owner@example.com"])
    }

    private func makeStoreFromBeforeSyncing(with id: UUID) throws {
        let current = NSManagedObjectModel.makeManagedObjectModel(for: SwiftDataStorage.models)!
        let model = current.copy() as! NSManagedObjectModel
        let newer = ["StoredMailbox", "StoredLastScan", "StoredSeenNotice", "StoredDismissedReceipt"]
        model.entities.removeAll { newer.contains($0.name!) }
        for entity in model.entities {
            let added = [
                "writer", "removed", "sourceMailbox", "sourceFinding", "sourceCorrection", "otherSources",
                "priceDecided", "renewalDecided", "stateDecided", "mergedIDs", "mergedOn", "mergedCountsBoth", "mergedKept",
                "ownerChanges", "sourceDismissedUntil", "confirmed",
            ]
            entity.properties.removeAll { added.contains($0.name) }
        }
        try makeStore(model, entity: "StoredSubscription", [
            "id": id, "saved": Date(), "name": "Rent", "amount": "850", "currency": "EUR", "intervalCount": 1,
            "intervalUnit": "month", "nextRenewal": "2027-01-31", "renewalDayOfMonth": 31, "category": "home",
            "state": "active",
        ])
    }

    /// A store of an earlier version with one record in it.
    private func makeStore(_ model: NSManagedObjectModel, entity: String, _ values: [String: Any]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        let file = try coordinator.addPersistentStore(
            ofType: NSSQLiteStoreType, configurationName: nil, at: store,
            options: [NSPersistentHistoryTrackingKey: true])
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        try context.performAndWait {
            NSEntityDescription.insertNewObject(forEntityName: entity, into: context).setValuesForKeys(values)
            try context.save()
        }
        try coordinator.remove(file)
    }
}
