import SwiftUI

/// A key, with modifiers or after another key, that performs an action.
struct Hotkey: Hashable {
    let key: Character
    var modifiers: EventModifiers = []
    /// The key to press and release first, such as the G in "G then E".
    var prefix: Character?

    static func key(_ key: Character, _ modifiers: EventModifiers = []) -> Hotkey {
        Hotkey(key: key, modifiers: modifiers)
    }

    /// For a key that doesn't type a character, such as an arrow.
    static func special(_ key: KeyEquivalent, _ modifiers: EventModifiers = []) -> Hotkey {
        Hotkey(key: key.character, modifiers: modifiers)
    }

    /// `G`, then this letter.
    static func go(_ letter: Character) -> Hotkey { Hotkey(key: letter, prefix: "g") }

    func matches(_ press: KeyPressed) -> Bool {
        // Which keys make a symbol such as `?` depends on the keyboard, so Shift isn't compared for those.
        let ignored: EventModifiers = key.isLetter || key.isSpecial ? [] : .shift
        return key == press.key && modifiers.subtracting(ignored) == press.modifiers.subtracting(ignored)
    }

    /// True for combinations that already mean something while text is being edited.
    var isTextEditing: Bool { modifiers == .command && "acvxz".contains(key) }

    /// One label for each key to press, in order.
    var keyLabels: [String] {
        let symbols: [(EventModifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1) + [key.keyLabel]
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(key)
        hasher.combine(modifiers.rawValue)
        hasher.combine(prefix)
    }
}

/// A key as it was pressed, in lower case.
struct KeyPressed {
    let key: Character
    let modifiers: EventModifiers
    var isRepeat = false
}

extension Character {
    /// Arrows and other keys that don't type a visible character.
    fileprivate var isSpecial: Bool { !keyLabel.elementsEqual(uppercased()) }

    fileprivate var keyLabel: String {
        switch self {
        case KeyEquivalent.upArrow.character: "↑"
        case KeyEquivalent.downArrow.character: "↓"
        case KeyEquivalent.return.character: "Enter"
        case KeyEquivalent.escape.character: "Esc"
        case KeyEquivalent.space.character: "Space"
        default: uppercased()
        }
    }
}
