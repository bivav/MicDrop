import Foundation

/// The text the user typed by hand since the last dictation, fix, or field change: a mirror of what the
/// keyboard's own keys put before the cursor. Words are learned from it.
public struct TypedRun: Equatable, Sendable {
    /// Longest run kept; older text is dropped from the front at a word boundary.
    public static let maxLength = 1000

    public private(set) var text = ""
    /// The run began right after a letter: its first letters are only a piece of a word.
    private var startsInsideWord = false

    public init(_ text: String = "") { self.text = text }

    /// The keyboard inserted `s` (a key, a space, a return). `before`: the character it went after, if any.
    public mutating func insert(_ s: String, after before: Character? = nil) {
        if text.isEmpty { startsInsideWord = before.map { $0.isLetter || $0.isNumber || "'’".contains($0) } ?? false }
        text += s
        if text.count > Self.maxLength {
            var tail = text.suffix(Self.maxLength)
            if let space = tail.firstIndex(where: \.isWhitespace) { tail = tail[space...]; startsInsideWord = false }
            text = String(tail)
        }
    }

    /// The keyboard deleted `count` characters before the cursor. Deleting past the run's start just empties it:
    /// what precedes the run was never part of it.
    public mutating func deleteBackward(_ count: Int = 1) {
        text = String(text.dropLast(count))
    }

    public mutating func reset() { self = TypedRun() }

    /// The run without a piece of a word at its start: what words are learned from.
    public var wholeWords: String {
        startsInsideWord ? String(text.drop { !$0.isWhitespace }) : text
    }

    /// The run without its leading and trailing whitespace: what gets sent to proofreading.
    public var core: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// `fixed` (the proofread core) wrapped in the run's own leading and trailing whitespace, so the
    /// spacing around what the user typed is exactly as before.
    public func replacement(fixed: String) -> String {
        let lead = String(text.prefix(while: \.isWhitespace))
        let trail = String(text.reversed().prefix(while: \.isWhitespace).reversed())
        return lead + fixed.trimmingCharacters(in: .whitespacesAndNewlines) + trail
    }
}
