import Foundation
import Observation
#if os(macOS)
import AppKit
#endif

/// Opens the app's own links from places that have no window, such as a reminder. Links from other places, such as
/// widgets, reach a window through `onOpenURL` in `SubsflowApp`.
@Observable
final class LinkOpener {
    /// A link that no window has shown yet.
    private(set) var pending: URL?

    func open(_ url: URL) {
        #if os(macOS)
        // There may be no window. Sent through the system, the link opens one.
        NSWorkspace.shared.open(
            [url], withApplicationAt: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
        #else
        pending = url
        #endif
    }

    /// The link that is waiting, which the caller then shows.
    func take() -> URL? {
        defer { if pending != nil { pending = nil } }
        return pending
    }
}
