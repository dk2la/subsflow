import Foundation
import SubsflowAdapters
import SubsflowCore
import SubsflowStorage

extension Library {
    /// The library on the owner's own data.
    static func open() throws -> Library {
        #if DEBUG
        if usesFakeGmail {
            return Library(
                core: Subsflow(
                    reader: FakeReceiptReader(), storage: try storage(), connector: FakeGmailConnector(),
                    secrets: InMemorySecrets()))
        }
        #endif
        return Library(
            core: Subsflow(
                reader: reader(), storage: try storage(), connector: GmailConnector(), secrets: KeychainSecrets()))
    }

    /// What reads Receipts. The only place that chooses it.
    private static func reader() -> any ReceiptReader { OnDeviceReceiptReader() }

    #if DEBUG
    /// Made-up Mailboxes, never together with the owner's own data.
    private static var usesFakeGmail: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["SUBSFLOW_FAKE_GMAIL"] != nil && environment["SUBSFLOW_STORE"] != nil
    }
    #endif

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
