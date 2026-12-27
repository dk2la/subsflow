import CoreData
import Foundation
import SubsflowCore
import SwiftData

/// Keeps the core's data in a SwiftData store on disk.
///
/// The records are made for syncing through CloudKit: every property has a default, and nothing relies on a record
/// being unique. `SyncedRecord` says how the records of several devices become one.
public actor SwiftDataStorage: ModelActor, Storage {
    public nonisolated let modelContainer: ModelContainer
    public nonisolated let modelExecutor: any ModelExecutor
    /// Identifies this device in the records it writes.
    let writer: String
    private let url: URL

    private static let records: [any SyncedRecord.Type] = [
        StoredSubscription.self, StoredUsageBasedService.self, StoredCharge.self, StoredScannedEmail.self,
        StoredMailbox.self, StoredLastScan.self, StoredSeenNotice.self, StoredDismissedReceipt.self,
    ]

    /// Every kind of record in the store.
    public static var models: [any PersistentModel.Type] { records.map { $0 } }

    /// Opens the store at a file URL, or creates it along with its folder.
    ///
    /// - Parameter sync: where to sync it. Without it the store stays on this device, and what changes meanwhile syncs
    ///   once it is opened with it.
    public init(url: URL, sync: ICloudSync? = nil) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let schema = Schema(Self.models)
        // Not `.automatic`, which would sync whenever the app has an iCloud container, even if it isn't asked to.
        let configuration = ModelConfiguration(
            schema: schema, url: url, cloudKitDatabase: sync.map { .private($0.containerID) } ?? .none)
        let container = try ModelContainer(for: schema, configurations: configuration)
        modelContainer = container
        modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(container))
        self.url = url
        writer = try Self.writer(for: url)
    }

    /// Tells when something in the store was saved, by this app or by syncing. Several changes in a row may be told
    /// as one.
    public nonisolated func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            // The URL in the notification may be written differently, such as with /private in front.
            let store = url.resolvingSymlinksInPath()
            let observer = NotificationCenter.default.addObserver(
                forName: .NSPersistentStoreRemoteChange, object: nil, queue: nil
            ) { notification in
                let changed = notification.userInfo?[NSPersistentStoreURLKey] as? URL
                if changed?.resolvingSymlinksInPath() == store { continuation.yield() }
            }
            nonisolated(unsafe) let token = observer
            continuation.onTermination = { _ in NotificationCenter.default.removeObserver(token) }
        }
    }

    /// Saves what `change` did to the records, or none of it if something fails.
    func write<Result>(_ change: () throws -> Result) throws -> Result {
        do {
            let result = try change()
            try modelContext.save()
            return result
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    /// This device's name for itself, kept in a file next to the store. It isn't in the store, which syncs, or in
    /// backups, so a device restored from another one's backup doesn't take over its name.
    private static func writer(for store: URL) throws -> String {
        var file = store.deletingPathExtension().appendingPathExtension("device")
        if let name = try? String(contentsOf: file, encoding: .utf8), !name.isEmpty { return name }
        let name = UUID().uuidString
        try Data(name.utf8).write(to: file, options: .atomic)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
        return name
    }
}
