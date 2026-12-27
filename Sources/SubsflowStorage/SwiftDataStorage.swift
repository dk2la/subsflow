import Foundation
import SubsflowCore
import SwiftData

/// Keeps the core's data in a SwiftData store on disk.
///
/// The records are ready for syncing through CloudKit: every property has a default, and nothing relies on a
/// record being unique. Two devices can each create a record for the same thing, so reading picks one of them
/// and saving removes the others.
@ModelActor
public actor SwiftDataStorage: Storage {
    /// Opens the store at a file URL, or creates it along with its folder.
    public init(url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let schema = Schema([
            StoredSubscription.self, StoredUsageBasedService.self, StoredCharge.self, StoredScannedEmail.self,
            StoredMailbox.self,
        ])
        // Without `.none`, SwiftData would start syncing by itself as soon as the app has an iCloud container.
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        self.init(modelContainer: try ModelContainer(for: schema, configurations: configuration))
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
}
