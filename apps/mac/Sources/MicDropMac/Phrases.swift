import DictationCore
import Foundation
import NaturalLanguage

/// Cuts what is heard into pieces that can be written while somebody is still talking. When everything is written in English,
/// a phrase has to be whole before it can be translated: other languages have their words in another order. What is said in
/// English is written word by word.
struct Phrases {
    struct Piece: Equatable {
        var text: String
        /// Written as it was heard. Otherwise it is translated first.
        var isReady: Bool
        /// So many letters of what was heard are used up with it.
        var end: Int
    }

    /// A comma only ends a phrase after this many words. Without any, it is cut after so many.
    static let least = 4, most = 14

    let english: Bool
    private(set) var used = 0
    private var goesOnInEnglish = false

    init(english: Bool) { self.english = english }

    /// What can be written now. `stands`: nothing new was heard for a moment, so the last word is whole too.
    func next(_ heard: String, stands: Bool) -> Piece? {
        let rest = heard.dropFirst(used)
        let whole = stands ? rest : rest[..<(rest.lastIndex(where: \.isWhitespace) ?? rest.startIndex)]
        guard !whole.allSatisfy(\.isWhitespace) else { return nil }
        func piece(_ end: String.Index, _ isReady: Bool) -> Piece {
            Piece(text: rest[..<end].trimmingCharacters(in: .whitespaces), isReady: isReady, end: used + rest.distance(from: rest.startIndex, to: end))
        }
        guard english, whole.contains(where: { $0.isLetter || $0.isNumber }) else { return piece(whole.endIndex, true) }
        let words = whole.split(whereSeparator: \.isWhitespace), latin = words.prefix { $0.allSatisfy(Self.isLatin) }
        if let last = latin.last, goesOnInEnglish && latin.count < 3 || latin.count > 2 && Self.isEnglish(String(rest[..<last.endIndex])) {
            return piece(last.endIndex, true)
        }
        var cut: String.Index?, count = 0
        for word in words {
            count += 1
            let isLast = word.endIndex == rest.endIndex
            if let end = word.last, Self.ends.contains(end) || end == "," && count >= Self.least, !isLast || stands { cut = word.endIndex }
        }
        if let cut { return piece(cut, false) }
        return stands || words.count >= Self.most ? piece(whole.endIndex, false) : nil
    }

    /// It is in the box now.
    mutating func take(_ piece: Piece) {
        used = piece.end
        goesOnInEnglish = english && piece.isReady && !(piece.text.last.map(Self.ends.contains) ?? false)
    }

    private static let ends: Set<Character> = [".", "?", "!", "।"]

    private static func isLatin(_ letter: Character) -> Bool {
        !letter.isLetter || letter.unicodeScalars.allSatisfy { $0.value < 0x250 || (0x300..<0x370).contains($0.value) || (0x1E00..<0x1F00).contains($0.value) }
    }

    /// Hinglish has the same letters, so those don't tell.
    private static func isEnglish(_ text: String) -> Bool {
        let finder = NLLanguageRecognizer()
        finder.processString(text)
        return finder.languageHypotheses(withMaximum: 1)[.english] ?? 0 > 0.7
    }
}

/// What was written in a box and may still change. It stands right before the cursor, and the next words may go on with it: after
/// a pause to think, a sentence isn't over.
struct BoxText {
    /// So much is looked at again, and a sentence that is over only this soon after it.
    static let long = 600, soon: TimeInterval = 30

    var place: Place
    /// As it was heard.
    var said = ""
    /// Letter by letter as it is in the box.
    var written = ""
    /// Where it begins there.
    var start = 0
    /// Its dictations in History.
    var records: [UUID] = []
    var at: TimeInterval = 0

    func goesOn(at now: TimeInterval) -> Bool {
        guard let last = written.last(where: { !$0.isWhitespace }) else { return false }
        return ".!?।".contains(last) ? now - at < Self.soon && said.count < Self.long : said.count < 3 * Self.long
    }

    /// With what comes next, as people write it.
    static func joined(_ written: String, _ more: String) -> String {
        guard let last = written.last, let first = more.first, !last.isWhitespace, !".,!?;:।…)".contains(first) else { return written + more }
        return written + " " + more
    }

    /// What has to go at the end of `old`, and what comes instead.
    static func change(_ old: String, to new: String) -> (gone: String, new: String) {
        let same = zip(old, new).prefix { $0 == $1 }.count
        return (String(old.dropFirst(same)), String(new.dropFirst(same)))
    }
}
