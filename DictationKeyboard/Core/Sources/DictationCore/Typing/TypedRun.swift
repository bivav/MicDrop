import Foundation

/// The text the user typed by hand since the last dictation, fix, or field change: a mirror of what the
/// keyboard's own keys put before the cursor. "Fix typos" proofreads only this run.
public struct TypedRun: Equatable, Sendable {
    /// Longest run kept; older text is dropped from the front at a word boundary.
    public static let maxLength = 1000
    /// Fewest non-whitespace characters before "Fix typos" is offered.
    public static let minOfferLength = 8

    public private(set) var text = ""

    public init(_ text: String = "") { self.text = text }

    /// The keyboard inserted `s` (a key, a space, a return).
    public mutating func insert(_ s: String) {
        text += s
        if text.count > Self.maxLength {
            var tail = text.suffix(Self.maxLength)
            if let space = tail.firstIndex(where: \.isWhitespace) { tail = tail[space...] }
            text = String(tail)
        }
    }

    /// The keyboard deleted `count` characters before the cursor. Deleting past the run's start just empties it:
    /// what precedes the run was never part of it.
    public mutating func deleteBackward(_ count: Int = 1) {
        text = String(text.dropLast(count))
    }

    public mutating func reset() { text = "" }

    /// Enough typed text (with at least one letter) to be worth proofreading.
    public var isOfferable: Bool {
        let core = text.filter { !$0.isWhitespace }
        return core.count >= Self.minOfferLength && core.contains(where: \.isLetter)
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
