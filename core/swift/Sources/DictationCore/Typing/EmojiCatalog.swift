import Foundation

/// Every emoji by category, in the order of Apple's emoji keyboard.
public enum EmojiCategory: String, CaseIterable, Sendable {
    case people, nature, food, activity, travel, objects, symbols, flags

    public var title: String {
        switch self {
        case .people: Strings.Emoji.people
        case .nature: Strings.Emoji.nature
        case .food: Strings.Emoji.food
        case .activity: Strings.Emoji.activity
        case .travel: Strings.Emoji.travel
        case .objects: Strings.Emoji.objects
        case .symbols: Strings.Emoji.symbols
        case .flags: Strings.Emoji.flags
        }
    }

    /// Leaves out emoji newer than this iOS knows, which would show as an empty box.
    public var emoji: [String] {
        data.split(whereSeparator: \.isWhitespace).map(String.init).filter(Self.isKnown)
    }

    static func isKnown(_ emoji: String) -> Bool {
        !emoji.unicodeScalars.contains { $0.properties.generalCategory == .unassigned }
    }

    private var data: String {
        switch self {
        case .people: EmojiData.people
        case .nature: EmojiData.nature
        case .food: EmojiData.food
        case .activity: EmojiData.activity
        case .travel: EmojiData.travel
        case .objects: EmojiData.objects
        case .symbols: EmojiData.symbols
        case .flags: EmojiData.flags
        }
    }
}

/// A skin tone, light to dark.
public enum EmojiTone: Int, CaseIterable, Sendable {
    case light, mediumLight, medium, mediumDark, dark

    private var scalar: Unicode.Scalar { Unicode.Scalar(UInt32(0x1F3FB + rawValue))! }

    private static let withoutTones = Set(EmojiData.withoutTones.split(whereSeparator: \.isWhitespace).map(String.init))
    /// What takes a tone: people, hands and other body parts.
    private static let bases = Set(EmojiData.toneBases.unicodeScalars)
    private static let handshake: Unicode.Scalar = "\u{1F91D}"
    private static let emojiStyle: Unicode.Scalar = "\u{FE0F}"

    public static func isSupported(by emoji: String) -> Bool {
        !withoutTones.contains(emoji) && emoji.unicodeScalars.contains(where: bases.contains)
    }

    /// `emoji` (without a tone) in this tone; unchanged when it has none.
    public func apply(to emoji: String) -> String {
        guard Self.isSupported(by: emoji) else { return emoji }
        var out = String.UnicodeScalarView()
        var toned = false // the scalar just added got a tone, which replaces its emoji-style selector
        for (i, scalar) in emoji.unicodeScalars.enumerated() {
            if toned, scalar == Self.emojiStyle { toned = false; continue }
            out.append(scalar)
            // Two people holding hands: the handshake between them takes no tone of its own.
            toned = Self.bases.contains(scalar) && (i == 0 || scalar != Self.handshake)
            if toned { out.append(self.scalar) }
        }
        return String(out)
    }
}

/// Recently used emoji and the skin tone last picked for each, kept on the phone only.
public struct EmojiHistory: Sendable, Equatable {
    public static let maxRecents = 40
    private static let recentsKey = "emojiRecents"
    private static let tonesKey = "emojiTones"

    /// As typed (with their tone), latest first.
    public private(set) var recents: [String]
    /// Base emoji → `EmojiTone.rawValue`.
    private var tones: [String: Int]

    public init(recents: [String] = [], tones: [String: Int] = [:]) {
        self.recents = recents
        self.tones = tones
    }

    public static func load(from defaults: UserDefaults) -> EmojiHistory {
        EmojiHistory(recents: defaults.stringArray(forKey: recentsKey) ?? [],
                     tones: defaults.dictionary(forKey: tonesKey) as? [String: Int] ?? [:])
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(recents, forKey: Self.recentsKey)
        defaults.set(tones, forKey: Self.tonesKey)
    }

    public mutating func used(_ emoji: String) {
        recents.removeAll { $0 == emoji }
        recents.insert(emoji, at: 0)
        if recents.count > Self.maxRecents { recents.removeLast(recents.count - Self.maxRecents) }
    }

    /// Remembers the tone for `base`; nil goes back to yellow.
    public mutating func setTone(_ tone: EmojiTone?, for base: String) { tones[base] = tone?.rawValue }

    public func tone(for base: String) -> EmojiTone? { tones[base].flatMap(EmojiTone.init) }

    /// `base` in the tone last picked for it.
    public func preferred(_ base: String) -> String { tone(for: base)?.apply(to: base) ?? base }
}
