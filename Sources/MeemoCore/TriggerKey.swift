/// Modifier keys that take part in a shortcut trigger. Raw values are stable
/// because they are persisted.
public struct TriggerModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let control = TriggerModifiers(rawValue: 1 << 0)
    public static let option = TriggerModifiers(rawValue: 1 << 1)
    public static let shift = TriggerModifiers(rawValue: 1 << 2)
    public static let command = TriggerModifiers(rawValue: 1 << 3)

    /// Modifiers that turn a keystroke into a shortcut rather than typing.
    public static let chord: TriggerModifiers = [.control, .option, .command]

    /// Glyphs in Apple's canonical order: ⌃⌥⇧⌘.
    var glyphs: String {
        var result = ""
        if contains(.control) { result += "⌃" }
        if contains(.option) { result += "⌥" }
        if contains(.shift) { result += "⇧" }
        if contains(.command) { result += "⌘" }
        return result
    }
}

/// What opens the picker.
///
/// - `character`: a typed character (default `:`). Matches on the produced
///   text, so it follows the keyboard layout, and only when no ⌃/⌥/⌘ is held.
/// - `shortcut`: any key combination (e.g. ⌘:, ⌃⌥E, F13). Matches on the
///   physical key code plus the exact modifier set, like any global hotkey.
public enum TriggerKey: Codable, Hashable, Sendable {
    case character(String)
    case shortcut(keyCode: UInt16, modifiers: TriggerModifiers, label: String)

    public static let `default` = TriggerKey.character(":")

    /// Typed-character presets offered in Settings.
    public static let characterPresets = [":", ";", "=", "-"]

    public var character: String? {
        if case .character(let c) = self { return c }
        return nil
    }

    public var isShortcut: Bool {
        if case .shortcut = self { return true }
        return false
    }

    /// Human-readable form: "Type :" or "⌘:".
    public var displayName: String {
        switch self {
        case .character(let c): return "Type \(c)"
        case .shortcut(_, _, let label): return label
        }
    }

    /// Whether a keyDown matches this trigger.
    public func matches(keyCode: UInt16, modifiers: TriggerModifiers, characters: String) -> Bool {
        switch self {
        case .character(let c):
            return !c.isEmpty && modifiers.isDisjoint(with: .chord) && characters == c
        case .shortcut(let code, let mods, _):
            return keyCode == code && modifiers == mods
        }
    }

    /// Builds a trigger from a recorded keystroke, or nil when the keystroke
    /// would hijack ordinary typing or editing (a plain letter, digit, space,
    /// Return, Tab, Delete, Escape or arrow key).
    ///
    /// - Parameters:
    ///   - characters: text the keystroke produces with Shift applied but
    ///     ⌃/⌥/⌘ ignored (`NSEvent.charactersIgnoringModifiers`).
    public static func recorded(
        keyCode: UInt16, modifiers: TriggerModifiers, characters: String
    ) -> TriggerKey? {
        let special = specialKeyNames[keyCode]
        let isChord = !modifiers.isDisjoint(with: .chord)

        if !isChord {
            if let special {
                // Bare function keys (F1–F20) make fine triggers; bare editing
                // and navigation keys do not.
                guard functionKeyCodes.contains(keyCode) else { return nil }
                return .shortcut(keyCode: keyCode, modifiers: modifiers, label: modifiers.glyphs + special)
            }
            guard characters.count == 1, let ch = characters.first,
                  !ch.isLetter, !ch.isNumber, !ch.isWhitespace,
                  !ch.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
                return nil
            }
            // A plain symbol (":", "§", "`"): keep typed-character semantics so
            // it follows the layout and respects the word-boundary rule.
            return .character(String(ch))
        }

        let name: String
        var shown = modifiers
        if let special {
            name = special
        } else if let ch = characters.first, characters.count == 1, !ch.isWhitespace {
            if ch.isLetter {
                name = String(ch).uppercased()
            } else {
                name = String(ch)
                // Shift already shows in the symbol: ⌘: rather than ⇧⌘:.
                shown.remove(.shift)
            }
        } else {
            name = "Key \(keyCode)"
        }
        return .shortcut(keyCode: keyCode, modifiers: modifiers, label: shown.glyphs + name)
    }

    // ANSI virtual key codes (Carbon kVK_*) whose characters aren't printable.
    static let functionKeyCodes: Set<UInt16> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,  // F1–F12
        105, 107, 113, 106, 64, 79, 80, 90,                       // F13–F20
    ]

    static let specialKeyNames: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18",
        80: "F19", 90: "F20",
        49: "Space", 36: "↩", 76: "⌤", 48: "⇥", 51: "⌫", 117: "⌦", 53: "⎋",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
    ]
}
