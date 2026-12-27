import SwiftUI

/// Performs actions as their hotkeys are pressed.
final class HotkeyDispatcher {
    private var prefix: (key: Character, pressed: Date)?
    private var held: (key: Character, action: AppAction, pressed: Date)?

    /// False if the key means nothing here and should go to the system.
    func press(_ press: KeyPressed, in workspace: Workspace) -> Bool {
        if let prefix, !press.isRepeat {
            self.prefix = nil
            if prefix.pressed.timeIntervalSinceNow > -1.5 {
                // The second key belongs to the first, even if the two together mean nothing.
                find(press, after: prefix.key)?.perform(workspace)
                return true
            }
        }
        if let action = find(press, after: nil) {
            guard action.isAvailable(workspace) else { return press.key != KeyEquivalent.escape.character }
            guard !press.isRepeat || action.repeats else { return true }
            if !press.isRepeat { held = (press.key, action, .now) }
            action.perform(workspace)
            return true
        }
        guard press.modifiers.isEmpty, AppAction.all.contains(where: { $0.hotkeys.contains { $0.prefix == press.key } })
        else { return false }
        if !press.isRepeat { prefix = (press.key, .now) }
        return true
    }

    func release(_ key: Character, in workspace: Workspace) {
        guard let held, held.key == key else { return }
        self.held = nil
        held.action.release?(workspace, -held.pressed.timeIntervalSinceNow)
    }

    private func find(_ press: KeyPressed, after prefix: Character?) -> AppAction? {
        AppAction.all.first { $0.hotkeys.contains { $0.prefix == prefix && $0.matches(press) } }
    }
}

/// Listens for hotkeys in its window. Place it inside the menu and dialog hosts, because an open menu or dialog has
/// the keyboard to itself.
struct HotkeyCatcher: View {
    let workspace: Workspace
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isMenuOpen) private var isMenuOpen

    var body: some View {
        let isPaused = !isEnabled || isMenuOpen
        KeyListener(workspace: workspace, isPaused: isPaused)
            .accessibilityHidden(true)
            .onChange(of: isPaused, initial: true) { workspace.isPaused = isPaused }
    }
}

#if os(macOS)
private struct KeyListener: NSViewRepresentable {
    let workspace: Workspace
    let isPaused: Bool

    func makeNSView(context: Context) -> ListeningView { ListeningView(workspace: workspace) }
    func updateNSView(_ view: ListeningView, context: Context) { view.isPaused = isPaused }

    /// Sees key events before SwiftUI does, so it doesn't depend on which view has the focus.
    final class ListeningView: NSView {
        var isPaused = false
        private let workspace: Workspace
        private let dispatcher = HotkeyDispatcher()
        private var monitor: Any?

        init(workspace: Workspace) {
            self.workspace = workspace
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            monitor.map(NSEvent.removeMonitor)
            monitor = nil
            guard newWindow != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
                self?.handles(event) == true ? nil : event
            }
        }

        private func handles(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, let key = event.hotkeyCharacter else { return false }
            if event.type == .keyUp {
                dispatcher.release(key, in: workspace)
                return false
            }
            guard !isPaused, !(window.firstResponder is NSText) else { return false }
            // With the system's keyboard navigation on, these keys may be meant for the control that has the focus.
            let controls: [KeyEquivalent] = [.space, .return, .upArrow, .downArrow]
            if NSApp.isFullKeyboardAccessEnabled, window.firstResponder !== window,
                controls.contains(where: { $0.character == key })
            {
                return false
            }
            return dispatcher.press(
                KeyPressed(key: key, modifiers: event.hotkeyModifiers, isRepeat: event.isARepeat), in: workspace)
        }
    }
}

extension NSEvent {
    fileprivate var hotkeyModifiers: EventModifiers {
        let known: [(NSEvent.ModifierFlags, EventModifiers)] = [
            (.command, .command), (.shift, .shift), (.option, .option), (.control, .control),
        ]
        return known.reduce(into: []) { if modifierFlags.contains($1.0) { $0.insert($1.1) } }
    }

    /// The character without modifiers other than Shift. On a layout with another alphabet, the letter that is on the
    /// same key of a Latin one.
    fileprivate var hotkeyCharacter: Character? {
        guard let typed = charactersIgnoringModifiers?.lowercased().first else { return nil }
        return typed.isLetter && !typed.isASCII ? Self.latinLetters[keyCode] ?? typed : typed
    }

    private static let latinLetters: [UInt16: Character] = [
        0: "a", 11: "b", 8: "c", 2: "d", 14: "e", 3: "f", 5: "g", 4: "h", 34: "i", 38: "j", 40: "k", 37: "l", 46: "m",
        45: "n", 31: "o", 35: "p", 12: "q", 15: "r", 1: "s", 17: "t", 32: "u", 9: "v", 13: "w", 7: "x", 16: "y", 6: "z",
    ]
}
#else
private struct KeyListener: UIViewRepresentable {
    let workspace: Workspace
    let isPaused: Bool

    func makeUIView(context: Context) -> ListeningView { ListeningView(workspace: workspace) }
    func updateUIView(_ view: ListeningView, context: Context) { view.isPaused = isPaused }

    /// Has the keyboard whenever no text field does. A text field takes it away, which turns the hotkeys off.
    final class ListeningView: UIView {
        var isPaused = false {
            didSet {
                guard isPaused != oldValue else { return }
                if isPaused { resignFirstResponder() } else { takeKeyboard() }
            }
        }
        private let workspace: Workspace
        private let dispatcher = HotkeyDispatcher()

        init(workspace: Workspace) {
            self.workspace = workspace
            super.init(frame: .zero)
            for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(takeKeyboard), name: name, object: nil)
            }
        }

        required init?(coder: NSCoder) { nil }

        override var canBecomeFirstResponder: Bool { !isPaused }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            takeKeyboard()
        }

        /// Waits until whatever had the keyboard has let go of it.
        @objc private func takeKeyboard() {
            Task { if window != nil, !isPaused { becomeFirstResponder() } }
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let unknown = presses.filter { press in
                guard !isPaused, let key = press.key, let character = key.hotkeyCharacter else { return true }
                return !dispatcher.press(
                    KeyPressed(key: character, modifiers: key.hotkeyModifiers), in: workspace)
            }
            if !unknown.isEmpty { super.pressesBegan(unknown, with: event) }
        }

        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            for press in presses { press.key?.hotkeyCharacter.map { dispatcher.release($0, in: workspace) } }
            super.pressesEnded(presses, with: event)
        }
    }
}

extension UIKey {
    fileprivate var hotkeyModifiers: EventModifiers {
        let known: [(UIKeyModifierFlags, EventModifiers)] = [
            (.command, .command), (.shift, .shift), (.alternate, .option), (.control, .control),
        ]
        return known.reduce(into: []) { if modifierFlags.contains($1.0) { $0.insert($1.1) } }
    }

    /// The character without modifiers other than Shift. On a layout with another alphabet, the letter that is on the
    /// same key of a Latin one.
    fileprivate var hotkeyCharacter: Character? {
        switch keyCode {
        case .keyboardUpArrow: return KeyEquivalent.upArrow.character
        case .keyboardDownArrow: return KeyEquivalent.downArrow.character
        case .keyboardReturnOrEnter: return KeyEquivalent.return.character
        case .keyboardEscape: return KeyEquivalent.escape.character
        default: break
        }
        let text = modifierFlags.contains(.shift) ? characters : charactersIgnoringModifiers
        guard let typed = text.lowercased().first else { return nil }
        let letter = keyCode.rawValue - UIKeyboardHIDUsage.keyboardA.rawValue
        guard typed.isLetter, !typed.isASCII, (0..<26).contains(letter) else { return typed }
        return Character(UnicodeScalar(UInt8(97 + letter)))
    }
}
#endif
