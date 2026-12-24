import Foundation

/// The learned words English doesn't have (romanized Nepali, say), and whether the text before the cursor is in that
/// language or in English. Keeps "kina" out of English sentences, and "kinda" out of Nepali ones.
public struct OwnWords: Sendable {
    /// Rarer words in the English list (la, ko, yo) don't say which language a sentence is in.
    static let commonInEnglish: Float = 125
    /// How many words back to look.
    static let reach = 5

    private let list: SwipeWords
    /// Lowercased. Names don't count: they fit either language.
    private let words: Set<String>

    public init(_ learned: LearnedWords, notIn list: SwipeWords) {
        self.list = list
        words = Set(learned.words.lazy
            .filter { $0.value.uses >= LearnedWords.minUsesWhenUnknown && !$0.value.text.contains(where: \.isUppercase) }
            .map(\.key)
            .filter { $0.count > 1 && list.commonness(of: $0) ?? 0 < Self.commonInEnglish })
    }

    public func contains(_ word: String) -> Bool { words.contains(word) }

    /// -1 (surely English) … 1 (surely the user's other language); 0 when the text doesn't say.
    public func lean(before text: String) -> Float {
        guard !words.isEmpty else { return 0 }
        var own: Float = 0, english: Float = 0
        for token in text.suffix(120).split(whereSeparator: \.isWhitespace).suffix(Self.reach) {
            guard let word = Words.word(in: token).map({ Words.plain($0).lowercased() }), word.count > 1 else { continue }
            let commonness = list.commonness(of: word)
            if let commonness, commonness >= Self.commonInEnglish { english += 1 }
            else if commonness == nil, words.contains(word) { own += 1 }
        }
        return (own - english) / (own + english + 1)
    }
}

extension SwipeWords {
    /// How common a word is (1...255); nil when the list doesn't have it. `word` is lowercased.
    func commonness(of word: String) -> Float? { find(word) { $0.commonness($1) } }

    /// The word with its usual capitals; nil when the list doesn't have it. `word` is lowercased.
    func written(_ word: String) -> String? { find(word) { String(decoding: $0.text($1), as: UTF8.self) } }

    private func find<T>(_ word: String, _ body: (Reader, Int) -> T) -> T? {
        let bytes = Array(word.utf8)
        guard let first = bytes.first, let last = bytes.last, 97...122 ~= first, 97...122 ~= last else { return nil }
        return read { reader in
            reader.group(first: Int(first) - 97, last: Int(last) - 97).first { i in
                let text = reader.text(i)
                return text.count == bytes.count && zip(text, bytes).allSatisfy { $0 | 0x20 == $1 | 0x20 }
            }.map { body(reader, $0) }
        }
    }
}
