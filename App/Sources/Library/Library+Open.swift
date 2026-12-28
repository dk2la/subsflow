import Foundation
import SubsflowAdapters
import SubsflowCore
import SubsflowStorage

/// The library on the owner's own data, kept in step with the store and with iCloud.
@Observable
final class OwnerData {
    /// Nil until it is known whether iCloud can be used.
    private(set) var library: Result<Library, any Error>?
    private var opening: Task<Void, Never>?
    private var refreshing: Task<Void, Never>?
    private let reminders: Reminders

    private let backgroundTime = BackgroundTime()

    init(reminders: Reminders) {
        self.reminders = reminders
        backgroundTime.scan = { [weak self] in await self?.scanInBackground() }
    }

    /// Opens the data once, however many windows ask for it, and returns when it is open. If it couldn't be opened, such
    /// as before the iPhone was first unlocked, this tries again.
    func open() async {
        if case .success = library { return }
        if opening == nil {
            opening = Task {
                await openStore()
                if case .success(let library) = library {
                    library.scans.nextBackgroundScanChanged = backgroundTime.request
                    library.scans.keepRunning = backgroundTime.finishInBackground
                }
                opening = nil
            }
        }
        await opening?.value
    }

    /// Opens the data if needed, and runs the Scans that are due. Cancel the task to stop early.
    func scanInBackground() async {
        await open()
        guard case .success(let library) = library else { return }
        // First, in case the system ends the app before the Scans are done.
        await library.scans.askForBackgroundTime()
        await library.scanInBackground()
    }

    private func openStore() async {
        #if DEBUG
        // For trying the app without touching the owner's data: `memory`, or the path of another store.
        switch ProcessInfo.processInfo.environment["SUBSFLOW_STORE"] {
        case "memory":
            library = .success(Library(core: Self.core(on: InMemoryStorage()), reminders: reminders))
            return
        case let path?:
            library = Result { Library(core: try core(at: URL(filePath: path)), reminders: reminders) }
            return
        case nil: break
        }
        #endif
        let folder = URL.applicationSupportDirectory.appending(path: Bundle.main.bundleIdentifier ?? "Subsflow")
        let url = folder.appending(path: "Subsflow.store")
        guard let sync = ICloudSync.ofThisBuild else {
            library = Result { Library(core: try core(at: url), reminders: reminders, widget: WidgetUpdater()) }
            return
        }
        #if DEBUG
        if ProcessInfo.processInfo.environment["SUBSFLOW_CREATE_SCHEMA"] != nil {
            do {
                try await Task.detached { try sync.createSchema() }.value
                print("The CloudKit schema is complete.")
                exit(0)
            } catch {
                print("The CloudKit schema couldn't be created: \(error)")
                exit(1)
            }
        }
        #endif
        await open(url, syncingWith: sync)
    }

    /// While the owner is signed out, the store is opened without syncing. With it, the system would clear the store,
    /// because the data belongs to the account.
    private func open(_ url: URL, syncingWith sync: ICloudSync) async {
        let health = sync.health()
        var isSyncing = await sync.account().allowsSyncing
        let library: Library
        do {
            library = Library(
                core: try core(at: url, sync: isSyncing ? sync : nil), reminders: reminders, widget: WidgetUpdater())
        } catch {
            self.library = .failure(error)
            return
        }
        library.syncStatus = .on
        self.library = .success(library)
        Task {
            for await health in health {
                library.syncStatus = health.status
                guard !isSyncing, health.account == .available else { continue }
                do {
                    await library.use(try core(at: url, sync: sync))
                    isSyncing = true
                } catch {
                    library.syncStatus = .off(.failing(error.localizedDescription))
                }
            }
        }
    }

    /// A core on the store at a URL. The library reloads whenever that store changes.
    private func core(at url: URL, sync: ICloudSync? = nil) throws -> Subsflow {
        let storage = try SwiftDataStorage(url: url, sync: sync)
        let changes = storage.changes()
        refreshing?.cancel()
        refreshing = Task { [weak self] in
            for await _ in changes {
                // iCloud delivers in bursts. What arrives during the pause is told once more after it.
                try? await Task.sleep(for: .milliseconds(300))
                if case .success(let library) = self?.library { await library.reload() }
            }
        }
        return Self.core(on: storage)
    }

    private static func core(on storage: any Storage) -> Subsflow {
        #if DEBUG
        // Made-up Mailboxes, never together with the owner's own data.
        let environment = ProcessInfo.processInfo.environment
        if environment["SUBSFLOW_FAKE_GMAIL"] != nil, environment["SUBSFLOW_STORE"] != nil {
            return Subsflow(
                reader: FakeReceiptReader(), storage: storage, connector: FakeGmailConnector(), secrets: fakeSecrets,
                openRouter: FakeOpenRouter(), readingSettings: fakeReadingSettings, now: fakeClock)
        }
        #endif
        return Subsflow(
            reader: OnDeviceReceiptReader(), storage: storage, connector: GmailConnector(), secrets: KeychainSecrets(),
            openRouter: OpenRouter(), readingSettings: readingSettings)
    }

    #if DEBUG
    private static let fakeSecrets = FakeSecrets()
    /// Runs ahead by `SUBSFLOW_HOURS_AHEAD`, to see what happens when a Scan is due.
    private static let fakeClock: @Sendable () -> Date = {
        let hours = ProcessInfo.processInfo.environment["SUBSFLOW_HOURS_AHEAD"].flatMap(Double.init) ?? 0
        return { Date(timeIntervalSinceNow: hours * 3600) }
    }()
    private static let fakeReadingSettings = InMemoryReadingSettings()
    private static let readingSettings = DeviceReadingSettings(suiteName: "subsflow-debug")
    #else
    private static let readingSettings = DeviceReadingSettings()
    #endif
}

extension ICloudSync {
    /// Nil if this build isn't signed for iCloud.
    fileprivate static var ofThisBuild: ICloudSync? {
        let container = Bundle.main.object(forInfoDictionaryKey: "SubsflowICloudContainer") as? String
        return container.flatMap { $0.isEmpty ? nil : ICloudSync(containerID: $0) }
    }
}

extension SyncHealth.Account {
    fileprivate var allowsSyncing: Bool { self == .available || self == .unavailable }
}
