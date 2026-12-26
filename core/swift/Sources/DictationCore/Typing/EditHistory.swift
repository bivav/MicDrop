import Foundation

/// What the keyboard changed right before the cursor, so that it can be undone and done again: iOS doesn't let a keyboard use
/// the undo of the app. For one text box, and only in memory.
///
/// Text is compared by scalar: in Nepali and Hindi a delete takes a vowel sign and leaves its letter.
public struct EditHistory: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Keys, emoji, suggestions and swiped words. One step for each word.
        case typing
        /// One step, up to the next key.
        case deleting
        /// One step for everything with the same number, such as a dictation that is typed while it is said.
        case whole(UUID)
    }

    public struct Step: Equatable, Sendable {
        public fileprivate(set) var removed: String
        public fileprivate(set) var inserted: String
        public let kind: Kind
        /// What was before and after it.
        fileprivate var lead: String
        fileprivate let tail: String
    }

    private static let limit = 200
    /// So much of what is around a step says where it was.
    private static let around = 64

    private var done: [Step] = []
    private var undone: [Step] = []

    public init() {}

    /// `inserted` went in where `removed` was, between `lead` and `tail`.
    public mutating func add(removed: String, inserted: String, after lead: String, before tail: String, as kind: Kind) {
        guard removed != inserted else { return }
        undone = []
        let new = Step(removed: removed, inserted: inserted, kind: kind, lead: String(lead.suffix(Self.around)),
                       tail: String(tail.prefix(Self.around)))
        // Letters deleted inside the word that is still being typed: a correction, not a step
        if kind == .typing, done.count > 1, let deleted = done.last, deleted.kind == .deleting, done[done.count - 2].kind == .typing,
           done[done.count - 2].inserted.count > deleted.removed.count,
           let word = done[done.count - 2].followed(by: deleted), word.goesOn(with: new), let both = word.followed(by: new) {
            done.removeLast(2)
            return keep(both)
        }
        if let last = done.last, last.kind == kind, kind != .typing || last.goesOn(with: new), let both = last.followed(by: new) {
            done.removeLast()
            return keep(both)
        }
        keep(new)
    }

    private mutating func keep(_ step: Step) {
        if step.removed != step.inserted { done.append(step) }
        if done.count > Self.limit { done.removeFirst() }
    }

    /// The step to undo: nil when there is none, or when its text isn't right before the cursor any more.
    public func undoable(before: String, after: String) -> Step? { done.last.flatMap { $0.isThere($0.inserted, before, after) ? $0 : nil } }
    public func redoable(before: String, after: String) -> Step? { undone.last.flatMap { $0.isThere($0.removed, before, after) ? $0 : nil } }

    public mutating func undo() { if let step = done.popLast() { undone.append(step) } }
    public mutating func redo() { if let step = undone.popLast() { done.append(step) } }
}

private extension EditHistory.Step {
    /// `text` is right before the cursor, with around it what was there. An app may show less than there is.
    func isThere(_ text: String, _ before: String, _ after: String) -> Bool {
        let whole = lead + text
        guard !before.isEmpty, !whole.isEmpty else {
            guard before.isEmpty, whole.isEmpty || whole.last?.isNewline == true && removed.isEmpty else { return false }
            return Self.goOn(alike: tail, after) // some apps show nothing after a return
        }
        return (before.ends(with: whole) || whole.ends(with: before) && before.count >= TypingRules.minTruncatedMatch)
            && Self.goOn(alike: tail, after)
    }

    private static func goOn(alike a: String, _ b: String) -> Bool {
        let isEnd = (a.allSatisfy(\.isWhitespace), b.allSatisfy(\.isWhitespace))
        return isEnd.0 || isEnd.1 ? isEnd.0 == isEnd.1 : a.hasPrefix(b) || b.hasPrefix(a)
    }

    /// Still the same word: `next` doesn't begin another one after a space.
    func goesOn(with next: Self) -> Bool {
        let stays = inserted.ends(with: next.removed) ? inserted.without(end: next.removed) : ""
        guard let last = stays.last, let first = next.inserted.first else { return true }
        if first.isWhitespace { return next.inserted.allSatisfy(\.isWhitespace) } // a swiped word brings its space
        return !last.isWhitespace
    }

    /// Both as one step, or nil when `next` was somewhere else.
    func followed(by next: Self) -> Self? {
        guard isThere(inserted, next.lead + next.removed, next.tail) else { return nil }
        var both = self
        if inserted.ends(with: next.removed) {
            both.inserted = inserted.without(end: next.removed) + next.inserted
        } else if next.removed.ends(with: inserted) {
            both.removed = next.removed.without(end: inserted) + removed
            both.inserted = next.inserted
            both.lead = next.lead
        } else {
            return nil
        }
        return both
    }
}

private extension String {
    func ends(with end: String) -> Bool { unicodeScalars.reversed().starts(with: end.unicodeScalars.reversed()) }
    func without(end: String) -> String { String(String.UnicodeScalarView(unicodeScalars.dropLast(end.unicodeScalars.count))) }
}
