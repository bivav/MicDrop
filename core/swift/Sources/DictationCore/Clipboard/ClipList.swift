import Foundation

/// A text that was copied.
public struct Clip: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var text: String
    public var copiedAt: Date
    /// Nil when it isn't a favourite.
    public var favouriteSince: Date?
    public var isFavourite: Bool { favouriteSince != nil }
    /// What the user calls it, such as "Home address". Only a favourite has one.
    public var name: String?
}

/// What is kept of what was copied, by the rules in `shared/features/clipboard.md`.
public struct ClipList: Codable, Equatable, Sendable {
    public static let maxRecent = 100
    public static let maxAge: TimeInterval = 30 * 86_400
    /// In UTF-16 units, which every app counts alike.
    public static let longest = 10_000
    public static let longestName = 40

    public private(set) var clips: [Clip] = []

    public init() {}

    /// The newest favourite first.
    public var favourites: [Clip] {
        clips.filter(\.isFavourite).sorted { $0.favouriteSince! > $1.favouriteSince! }
    }

    /// The last one copied first, without the favourites.
    public var recent: [Clip] { clips.filter { !$0.isFavourite }.sorted { $0.copiedAt > $1.copiedAt } }

    public static func isWorthKeeping(_ text: String) -> Bool { !isBlank(text) && text.utf16.count <= longest }

    public static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }

    /// Swift takes é written in two ways for the same text, and Kotlin doesn't. What was copied is kept as it is.
    private static func same(_ a: String, _ b: String) -> Bool { a.utf8.elementsEqual(b.utf8) }

    public mutating func add(_ text: String, now: Date) {
        guard Self.isWorthKeeping(text) else { return }
        _ = put(text, now: now)
        prune(now: now)
    }

    /// Where it is now. The list may be too long after it.
    private mutating func put(_ text: String, now: Date) -> Int {
        if let i = clips.firstIndex(where: { Self.same($0.text, text) }) {
            clips[i].copiedAt = now
            return i
        }
        clips.append(Clip(id: UUID(), text: text, copiedAt: now))
        return clips.count - 1
    }

    /// Nothing happens when the new text isn't worth keeping. Another one with the same text goes, and passes on that it was a favourite,
    /// and its name.
    public mutating func edit(_ id: UUID, to text: String) {
        guard Self.isWorthKeeping(text), let i = clips.firstIndex(where: { $0.id == id }) else { return }
        clips[i].text = text
        guard let other = clips.firstIndex(where: { $0.id != id && Self.same($0.text, text) }) else { return }
        if clips[i].favouriteSince == nil { clips[i].favouriteSince = clips[other].favouriteSince }
        if clips[i].name == nil { clips[i].name = clips[other].name }
        clips.remove(at: other)
    }

    /// One that no longer is a favourite counts as copied now, or its age could delete it at once.
    public mutating func setFavourite(_ id: UUID, _ on: Bool, now: Date) {
        guard let i = clips.firstIndex(where: { $0.id == id }), clips[i].isFavourite != on else { return }
        clips[i].favouriteSince = on ? now : nil
        if !on { (clips[i].copiedAt, clips[i].name) = (now, nil) }
        prune(now: now)
    }

    /// One with a name is a favourite, so it stays. A name that another text had is taken from that one. An empty one takes it away.
    public mutating func setName(_ id: UUID, _ name: String, now: Date) {
        guard let i = clips.firstIndex(where: { $0.id == id }) else { return }
        let name = Self.cleanName(name)
        guard !name.isEmpty else { return clips[i].name = nil }
        for j in clips.indices where clips[j].name.map({ Self.isSameName($0, name) }) == true { clips[j].name = nil }
        clips[i].name = name
        if !clips[i].isFavourite { clips[i].favouriteSince = now }
    }

    /// A text that was written in the app, not copied: a favourite, with or without a name. It is one before the list is cut, or the
    /// oldest copy would make room for it.
    public mutating func save(_ text: String, name: String, now: Date) {
        guard Self.isWorthKeeping(text) else { return }
        let i = put(text, now: now), id = clips[i].id
        if !clips[i].isFavourite { clips[i].favouriteSince = now }
        prune(now: now)
        if !Self.cleanName(name).isEmpty { setName(id, name, now: now) }
    }

    private static func cleanName(_ name: String) -> String {
        let name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return name.prefix(longestName).trimmingCharacters(in: .whitespaces)
    }

    /// "Home address" and "home-address" are the same name. "Work 🏠" and "Work 💼" are two, and so are "C++" and "C#".
    static func isSameName(_ a: String, _ b: String) -> Bool {
        func core(_ name: String) -> String {
            let core = name.lowercased().filter { !$0.isWhitespace && !"-‐‑".contains($0) }
            return core.isEmpty ? name : core
        }
        return core(a) == core(b)
    }

    /// Whether two names are the same when they are said: nobody says 🏠.
    public static func soundsSame(_ a: String, _ b: String) -> Bool { nameWords(a) == nameWords(b) }

    /// What of a name is said: "Mum's" is Mum. One without letters is only itself.
    static func nameWords(_ name: String) -> [String] {
        let words = name.lowercased().replacing(/(\p{L})['’]s\b/) { $0.1 }.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return words.isEmpty ? [name] : words
    }

    public mutating func delete(_ id: UUID) { clips.removeAll { $0.id == id } }

    /// All but the favourites.
    public mutating func clear() { clips.removeAll { !$0.isFavourite } }

    public mutating func prune(now: Date) {
        let kept = Set(recent.prefix(Self.maxRecent).filter { now.timeIntervalSince($0.copiedAt) <= Self.maxAge }.map(\.id))
        clips.removeAll { !$0.isFavourite && !kept.contains($0.id) }
    }
}
