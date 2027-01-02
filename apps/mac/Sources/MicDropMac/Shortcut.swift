import AppKit

/// The key that starts and ends the talking. End, unless another one was picked.
struct Shortcut: Codable, Equatable, Sendable {
    var key: Int64
    /// ⌃ ⌥ ⇧ ⌘ that go with it.
    var modifiers: UInt64 = 0
    /// What the key types, for its name: "D".
    var letter = ""

    static let end = Shortcut(key: 119)
    static let allModifiers: CGEventFlags = [.maskCommand, .maskShift, .maskControl, .maskAlternate]

    /// Keys that write nothing, so they can be used by themselves.
    private static let quiet: [Int64: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        115: "Home", 119: "End", 116: "Page Up", 121: "Page Down", 114: "Help"]
    /// Return, Enter, Tab, both Deletes, Esc and the arrows.
    private static let needed: Set<Int64> = [36, 76, 48, 51, 117, 53, 123, 124, 125, 126]
    /// The right-hand ones work alone; the bit tells that this very key is down.
    private static let alone: [Int64: (name: String, bit: UInt64)] = [54: ("Right ⌘", 0x10), 61: ("Right ⌥", 0x40), 62: ("Right ⌃", 0x2000)]

    var isModifier: Bool { Self.alone[key] != nil }

    var name: String {
        if let alone = Self.alone[key] { return alone.name }
        let flags = CGEventFlags(rawValue: modifiers)
        let signs = [(CGEventFlags.maskControl, "⌃"), (.maskAlternate, "⌥"), (.maskShift, "⇧"), (.maskCommand, "⌘")].filter { flags.contains($0.0) }.map(\.1).joined()
        let own = Self.quiet[key] ?? (key == 49 ? "Space" : letter.isEmpty ? "Key \(key)" : letter.uppercased())
        return signs.isEmpty ? own : signs + (own.count > 1 ? " " : "") + own
    }

    /// Nil: not a right-hand modifier. Otherwise whether it is down after this event.
    static func isDown(_ key: Int64, _ flags: CGEventFlags) -> Bool? { alone[key].map { flags.rawValue & $0.bit != 0 } }

    /// Whether this key puts a letter into a text.
    static func writes(_ key: Int64, _ flags: CGEventFlags) -> Bool {
        quiet[key] == nil && !needed.contains(key) && flags.isDisjoint(with: [.maskCommand, .maskControl])
    }

    enum Pick: Equatable { case yes(Shortcut), no(String), cancel }

    /// Whether a pressed key can be the shortcut without taking something you need from every app.
    static func pick(_ key: Int64, _ flags: CGEventFlags, letter: String = "") -> Pick {
        let held = flags.intersection(allModifiers)
        if alone[key] != nil { return .yes(Shortcut(key: key)) }
        if [55, 58, 59, 56, 60, 63, 57].contains(key) { return .no(MacText.Settings.rightSideOnly) }
        if key == 53, held.isEmpty { return .cancel }
        if needed.contains(key) { return .no(MacText.Settings.keyNeeded) }
        if quiet[key] == nil, held.isDisjoint(with: [.maskAlternate, .maskControl]) { return .no(MacText.Settings.needsModifier) }
        return .yes(Shortcut(key: key, modifiers: held.rawValue, letter: quiet[key] == nil && key != 49 ? letter : ""))
    }
}
