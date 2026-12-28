import CoreData
import Foundation
import SubsflowCore
import SubsflowStorage
import SwiftData

/// Carries records between the stores of several devices as iCloud does: each device sends the records it added
/// or changed, then takes over what is on the server. When two devices changed one record, whichever sends last
/// wins, however old its change is.
///
/// It knows nothing about particular models, so it works for new ones too.
final class FakeICloud {
    private typealias Fields = [String: NSObject]
    private var server: [UUID: (entity: String, fields: Fields)] = [:]

    /// One device and its store.
    final class Device {
        let url: URL
        fileprivate var known: [URL: (id: UUID, fields: [String: NSObject])] = [:]
        private let reader: any ReceiptReader

        init(in folder: URL, _ name: String, reader: any ReceiptReader = CountingReader()) {
            url = folder.appending(path: name).appending(path: "Subsflow.store")
            self.reader = reader
        }

        /// The app opened on this device on a day.
        func open(on day: String) throws -> Subsflow { core(try storage(), on: day) }

        func storage() throws -> SwiftDataStorage { try SwiftDataStorage(url: url) }

        func core(_ storage: SwiftDataStorage, on day: String) -> Subsflow {
            let now = CalendarDay(day)!.date
            return Subsflow(reader: reader, storage: storage, now: { now }, timeZone: { .gmt })
        }
    }

    /// Whether anything on the server has this text in it.
    func holds(_ text: String) -> Bool {
        server.values.contains { record in
            record.fields.values.contains { field in
                (field as? String)?.contains(text) ?? (field as? Data)?.contains(Data(text.utf8)) ?? false
            }
        }
    }

    /// Lets devices go online, in this order, until each has everything.
    func sync(_ devices: Device...) throws {
        for device in devices + devices { try exchange(device) }
    }

    /// The device goes online: it sends its changes, then receives the others'.
    func exchange(_ device: Device) throws {
        _ = try device.storage()
        let context = try openStore(at: device.url)
        // It may be used only on its own queue. Otherwise Core Data crashes now and then.
        try context.performAndWait { try exchange(device, in: context) }
    }

    private func exchange(_ device: Device, in context: NSManagedObjectContext) throws {
        for entity in context.persistentStoreCoordinator!.managedObjectModel.entities {
            for object in try context.fetch(NSFetchRequest<NSManagedObject>(entityName: entity.name!)) {
                let address = object.objectID.uriRepresentation()
                let fields = Self.fields(of: object)
                let id = device.known[address]?.id ?? UUID()
                guard device.known[address]?.fields != fields else { continue }
                server[id] = (entity.name!, fields)
                device.known[address] = (id, fields)
            }
        }

        var received: [(NSManagedObject, UUID, Fields)] = []
        let addresses = Dictionary(uniqueKeysWithValues: device.known.map { ($1.id, $0) })
        for (id, record) in server {
            let object: NSManagedObject
            if let address = addresses[id] {
                guard device.known[address]!.fields != record.fields else { continue }
                object = context.object(
                    with: context.persistentStoreCoordinator!.managedObjectID(forURIRepresentation: address)!)
            } else {
                object = NSEntityDescription.insertNewObject(forEntityName: record.entity, into: context)
            }
            object.setValuesForKeys(record.fields)
            received.append((object, id, record.fields))
        }
        guard !received.isEmpty else { return }
        try context.save()
        for (object, id, fields) in received {
            device.known[object.objectID.uriRepresentation()] = (id, fields)
        }
    }

    private static func fields(of object: NSManagedObject) -> Fields {
        object.dictionaryWithValues(forKeys: Array(object.entity.attributesByName.keys)).mapValues { $0 as! NSObject }
    }

    /// A second connection to the store, as the system's syncing has.
    private func openStore(at url: URL) throws -> NSManagedObjectContext {
        let model = NSManagedObjectModel.makeManagedObjectModel(for: SwiftDataStorage.models)!
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(
            ofType: NSSQLiteStoreType, configurationName: nil, at: url,
            options: [
                NSPersistentHistoryTrackingKey: true, NSPersistentStoreRemoteChangeNotificationPostOptionKey: true,
            ])
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }
}
