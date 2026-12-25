import Foundation

/// A text that was copied.
public struct Clip: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var text: String
    public var copiedAt: Date
    /// Nil when it isn't a favourite.
    public var favouriteSince: Date?
    public var isFavourite: Bool { favouriteSince != nil }
}

/// What is kept of what was copied, by the rules in `shared/features/clipboard.md`.
public struct ClipList: Codable, Equatable, Sendable {
    public static let maxRecent = 100
    public static let maxAge: TimeInterval = 30 * 86_400
    /// In UTF-16 units, which every app counts alike.
    public static let longest = 10_000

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
        if let i = clips.firstIndex(where: { Self.same($0.text, text) }) {
            clips[i].copiedAt = now
        } else {
            clips.append(Clip(id: UUID(), text: text, copiedAt: now))
        }
        prune(now: now)
    }

    /// Nothing happens when the new text isn't worth keeping. Another one with the same text goes, and passes on that it was a favourite.
    public mutating func edit(_ id: UUID, to text: String) {
        guard Self.isWorthKeeping(text), let i = clips.firstIndex(where: { $0.id == id }) else { return }
        clips[i].text = text
        guard let other = clips.firstIndex(where: { $0.id != id && Self.same($0.text, text) }) else { return }
        if clips[i].favouriteSince == nil { clips[i].favouriteSince = clips[other].favouriteSince }
        clips.remove(at: other)
    }

    /// One that no longer is a favourite counts as copied now, or its age could delete it at once.
    public mutating func setFavourite(_ id: UUID, _ on: Bool, now: Date) {
        guard let i = clips.firstIndex(where: { $0.id == id }), clips[i].isFavourite != on else { return }
        clips[i].favouriteSince = on ? now : nil
        if !on { clips[i].copiedAt = now }
        prune(now: now)
    }

    public mutating func delete(_ id: UUID) { clips.removeAll { $0.id == id } }

    /// All but the favourites.
    public mutating func clear() { clips.removeAll { !$0.isFavourite } }

    public mutating func prune(now: Date) {
        let kept = Set(recent.prefix(Self.maxRecent).filter { now.timeIntervalSince($0.copiedAt) <= Self.maxAge }.map(\.id))
        clips.removeAll { !$0.isFavourite && !kept.contains($0.id) }
    }
}
