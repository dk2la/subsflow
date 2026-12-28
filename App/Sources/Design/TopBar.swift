import SwiftUI

/// The 52 px bar at the top of each column. On the Mac it also moves the window.
struct TopBar<Content: View>: View {
    /// True for the column in the window's top left corner, which holds the Mac's window buttons.
    var isLeading = false
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 8) { content }
            .padding(.leading, leadingInset)
            .padding(.trailing, 12)
            .frame(maxWidth: .infinity, minHeight: Metrics.topBarHeight, alignment: .leading)
            #if os(macOS)
            .background { Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()) }
            #endif
    }

    private var leadingInset: CGFloat {
        #if os(macOS)
        isLeading ? 88 : 20
        #else
        12
        #endif
    }
}

#if os(macOS)
/// Sets up what SwiftUI can't: starts without a focused field, and centres the window buttons in the top bar, where T3 Code puts them. AppKit moves them back whenever it lays
/// out the title bar, so this repeats after each change that causes it.
struct WindowSetup: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { PlacementView() }
    func updateNSView(_ view: NSView, context: Context) { (view as? PlacementView)?.place() }

    private final class PlacementView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            for name in [
                NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification,
                NSWindow.didResignKeyNotification, NSWindow.didExitFullScreenNotification,
            ] {
                NotificationCenter.default.addObserver(self, selector: #selector(place), name: name, object: window)
            }
            place()
            // AppKit would otherwise start with the search field focused.
            Task { window.makeFirstResponder(nil) }
        }

        @objc func place() {
            let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
            guard let window, !window.styleMask.contains(.fullScreen),
                let titleBar = window.standardWindowButton(.closeButton)?.superview,
                let container = titleBar.superview
            else { return }
            let height = Metrics.topBarHeight
            container.frame = NSRect(x: 0, y: window.frame.height - height, width: window.frame.width, height: height)
            titleBar.frame = container.bounds
            let buttons = kinds.compactMap(window.standardWindowButton)
            guard buttons.count == 3 else { return }
            let spacing = buttons[1].frame.minX - buttons[0].frame.minX
            for (index, button) in buttons.enumerated() {
                button.setFrameOrigin(
                    NSPoint(x: 16 + CGFloat(index) * spacing, y: (height - button.frame.height) / 2))
            }
        }
    }
}
#endif
