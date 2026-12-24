import Foundation

/// What suggestions need to know about the text before the cursor.
public struct TypingContext: Equatable, Sendable {
    /// The word being typed, as typed; empty after a space.
    public let partial: String
    /// The word before it in the same sentence, lowercased; nil at the start of one.
    public let previous: String?
    /// False inside something that isn't a plain word (a number, link, email or handle): nothing to suggest.
    public let isWord: Bool

    /// `after` is the text after the cursor: inside a word there is nothing to suggest, since only the part
    /// before the cursor could be replaced.
    public init(before: String?, after: String? = nil) {
        let before = Substring(before ?? "")
        let token = before.suffix(while: { !$0.isWhitespace })
        // Opening punctuation isn't part of the word: ("hel → hel
        let word = token.drop(while: { !Words.isLetter($0) && !$0.isNumber && !"@#/".contains($0) })
        let insideWord = after?.first.map { Words.isLetter($0) || $0.isNumber } ?? false
        isWord = !insideWord && (word.isEmpty ? token.isEmpty : word.allSatisfy(Words.isPartOfWord))
        partial = isWord ? Words.plain(word) : ""
        previous = Words.last(in: before.dropLast(token.count))
    }
}

/// How text splits into words, for suggestions and learning.
enum Words {
    static func isLetter(_ c: Character) -> Bool { c.isLetter }
    static func isPartOfWord(_ c: Character) -> Bool { c.isLetter || c == "'" || c == "\u{2019}" }
    /// With straight apostrophes, as every word list here has them.
    static func plain(_ s: some StringProtocol) -> String { s.replacingOccurrences(of: "\u{2019}", with: "'") }

    /// `token` without the punctuation around it; nil when what's left isn't a plain word.
    static func word(in token: Substring) -> Substring? {
        let core = token.drop(while: { !$0.isLetter && !$0.isNumber && !"@#/".contains($0) })
            .reversed().drop(while: { !$0.isLetter && !$0.isNumber }).reversed()
        let word = Substring(String(core))
        return !word.isEmpty && word.allSatisfy(isPartOfWord) ? word : nil
    }

    static func endsSentence(_ token: Substring) -> Bool { token.last.map { ".!?…।".contains($0) } ?? false }

    /// The last word of the sentence `text` is in the middle of, lowercased.
    static func last(in text: Substring) -> String? {
        let gap = text.suffix(while: \.isWhitespace)
        guard !gap.contains(where: \.isNewline) else { return nil }
        let token = text.dropLast(gap.count).suffix(while: { !$0.isWhitespace })
        guard !endsSentence(token) else { return nil }
        return word(in: token).map { plain($0).lowercased() }
    }
}

extension Substring {
    fileprivate func suffix(while predicate: (Character) -> Bool) -> Substring {
        var start = endIndex
        while start > startIndex, predicate(self[index(before: start)]) { start = index(before: start) }
        return self[start...]
    }
}
