import Foundation
import SubsflowAdapters
import SubsflowCore
import SubsflowStorage

extension Library {
    /// The library on the owner's own data.
    static func open() throws -> Library {
        Library(core: Subsflow(reader: OnDeviceReceiptReader(), storage: try storage()))
    }

    private static func storage() throws -> any Storage {
        #if DEBUG
        // For trying the app without touching the owner's data: `memory`, or the path of another store.
        switch ProcessInfo.processInfo.environment["SUBSFLOW_STORE"] {
        case "memory": return InMemoryStorage()
        case let path?: return try SwiftDataStorage(url: URL(filePath: path))
        case nil: break
        }
        #endif
        let folder = URL.applicationSupportDirectory.appending(path: Bundle.main.bundleIdentifier ?? "Subsflow")
        return try SwiftDataStorage(url: folder.appending(path: "Subsflow.store"))
    }
}
