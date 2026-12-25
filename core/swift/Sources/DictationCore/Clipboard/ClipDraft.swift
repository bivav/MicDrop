import Foundation

/// A copied text while it is edited, before and after the cursor. The keys type into it.
public struct ClipDraft: Equatable, Sendable {
    public let id: UUID
    public private(set) var before: String
    public private(set) var after = ""

    public init(id: UUID, text: String) {
        self.id = id
        before = text
    }

    public var text: String { before + after }
    /// In UTF-16 units, as text views count.
    public var cursor: Int { before.utf16.count }
    public var canBeSaved: Bool { ClipList.isWorthKeeping(text) }

    public mutating func insert(_ new: String) { before += new }

    /// One character, or in Nepali and its neighbours one sign: what a text box does.
    public mutating func deleteBackward() {
        guard let last = before.last else { return }
        if TypingRules.deleteBackwardCount(for: String(last)) > 1 { before.unicodeScalars.removeLast() } else { before.removeLast() }
    }

    public mutating func deleteWord() { before.removeLast(TypingRules.wordDeletionCount(before: before)) }

    /// Never into the middle of a character, as an emoji has one.
    public mutating func moveCursor(to offset: Int) {
        let text = text, units = text.utf16
        let wanted = units.index(units.startIndex, offsetBy: min(max(0, offset), units.count))
        let place = wanted == text.endIndex ? wanted : text.rangeOfComposedCharacterSequence(at: wanted).lowerBound
        before = String(text[..<place])
        after = String(text[place...])
    }
}
