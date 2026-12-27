import CloudKit
import CoreData
import Network
import SubsflowCore

/// The owner's private iCloud, which `SwiftDataStorage` syncs through.
///
/// Create it only in a build whose entitlements include the container. In any other build CloudKit stops the app.
public struct ICloudSync: Sendable {
    /// Such as `iCloud.com.example.subsflow`.
    public let containerID: String
    private let container: CKContainer

    public init(containerID: String) {
        self.containerID = containerID
        container = CKContainer(identifier: containerID)
    }

    /// Whether the owner's iCloud account can be used.
    public func account() async -> SyncHealth.Account {
        switch try? await container.accountStatus() {
        case .available: .available
        case .noAccount: .signedOut
        case .restricted: .restricted
        default: .unavailable
        }
    }

    /// What happens to syncing, starting now. Ask for it before opening the store, or the first steps are missed.
    public func health() -> AsyncStream<SyncHealth> {
        let (signals, signal) = AsyncStream.makeStream(of: Signal.self)
        let center = NotificationCenter.default
        let accountChanges = center.addObserver(forName: .CKAccountChanged, object: nil, queue: nil) { _ in
            signal.yield(.accountChanged)
        }
        let events = center.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: nil
        ) { notification in
            let key = NSPersistentCloudKitContainer.eventNotificationUserInfoKey
            if let event = notification.userInfo?[key] as? NSPersistentCloudKitContainer.Event {
                if let ended = Signal(event) { signal.yield(ended) }
            }
        }
        nonisolated(unsafe) let observers = [accountChanges, events]
        let network = NWPathMonitor()
        network.pathUpdateHandler = { signal.yield(.online($0.status == .satisfied)) }
        network.start(queue: .global(qos: .utility))
        signal.onTermination = { _ in
            observers.forEach(NotificationCenter.default.removeObserver)
            network.cancel()
        }
        signal.yield(.accountChanged)

        return AsyncStream { continuation in
            let task = Task {
                var health = SyncHealth()
                for await signal in signals {
                    switch signal {
                    case .accountChanged: health.account = await account()
                    case .online(let isOnline): health.isOnline = isOnline
                    case .finished(let step, let problem): health.finished(step, problem: problem)
                    }
                    continuation.yield(health)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private enum Signal: Sendable {
        case accountChanged
        case online(Bool)
        case finished(SyncHealth.Step, problem: String?)

        /// Nil for a step that hasn't ended, or that was dropped because the same one was already waiting.
        init?(_ event: NSPersistentCloudKitContainer.Event) {
            guard event.endDate != nil else { return nil }
            let step: SyncHealth.Step
            switch event.type {
            case .setup: step = .settingUp
            case .import: step = .receiving
            case .export: step = .sending
            @unknown default: return nil
            }
            guard !event.succeeded else {
                self = .finished(step, problem: nil)
                return
            }
            // The code Apple gives in TN3163. It has no public name.
            if let error = event.error as NSError?, error.domain == NSCocoaErrorDomain, error.code == 134_417 {
                return nil
            }
            self = .finished(step, problem: event.error?.localizedDescription ?? "Unknown error")
        }
    }
}
