import Foundation

/// Raw as people text it: ".." where there is a gap, and no commas or full stops. By rules, without the internet.
public enum RawText {
    private enum Sign { case none, comma, stop, question }

    /// A comma is a gap only between parts of at least so many words.
    private static let longPart = 4
    private static let gap = ".."
    private static let closing = "\"'”’)]"
    /// They keep their full stop.
    private static let short: Set<String> = ["mr", "mrs", "ms", "dr", "prof", "st", "jr", "sr", "vs", "etc", "approx", "rs"]

    /// `isGrowing`: more is being said, so what the last sign becomes isn't known yet, and it is left out.
    public static func write(_ text: String, isGrowing: Bool = false) -> String {
        let pieces = split(withoutNotes(text)), words = pieces.filter(\.isWord).map { read($0.text) }
        let laughs = laughs(in: pieces.filter(\.isWord).map(\.text))
        var result = "", place = 0, sinceGap = 0, hasGap = false
        for piece in pieces {
            guard piece.isWord else { result += piece.text; continue }
            let word = words[place]
            place += 1
            sinceGap += 1
            result += spoken(word.core)
            let isLast = place == words.count
            if let laugh = laughs.first(where: { $0.words.contains(place - 1) }) {
                result += word.end
                if place == laugh.words.upperBound {
                    sinceGap = 0
                    if !laugh.hasEmoji, !(isLast && isGrowing) { result += " " + DevanagariData.laughEmoji }
                }
                continue
            }
            switch word.sign {
            case .stop where isLast: if hasGap, !isGrowing { result += gap }
            case .stop: result += gap; hasGap = true; sinceGap = 0
            case .comma where !isLast && sinceGap >= longPart && isLong(words[place...].map(\.sign)): result += gap; hasGap = true; sinceGap = 0
            case .question: sinceGap = 0
            case .comma, .none: break
            }
            result += word.end
        }
        return result
    }

    // MARK: A laugh

    private static let laugh = pattern(DevanagariData.laughs), laughApart = pattern(DevanagariData.laughsApart)
    private static func pattern(_ list: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: "^(?:" + list.split(whereSeparator: \.isWhitespace).joined(separator: "|") + ")$")
    }

    /// "[laughter]", "(laughs)" and "*laughing*" are "haha".
    private static func withoutNotes(_ text: String) -> String {
        laughNote.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "haha")
    }
    private static let laughNote = try! NSRegularExpression(
        pattern: "[\\[(*](?:" + DevanagariData.laughNotes.split(whereSeparator: \.isWhitespace).joined(separator: "|") + ")[\\])*]", options: .caseInsensitive)

    /// Where somebody laughs: "hahaha", or "ha" twice in a row, which once can be Nepali. `hasEmoji`: there is one already.
    private static func laughs(in words: [String]) -> [(words: Range<Int>, hasEmoji: Bool)] {
        var found: [(words: Range<Int>, hasEmoji: Bool)] = [], start = 0
        while start < words.count {
            var end = start, isLaugh = false
            while end < words.count, let whole = isWholeLaugh(words[end]) { (end, isLaugh) = (end + 1, isLaugh || whole) }
            if isLaugh || end - start >= 2 {
                found.append((start..<end, words[max(0, start - 1)..<min(end + 1, words.count)].contains(where: hasEmoji)))
            }
            start = max(end, start + 1)
        }
        return found
    }

    /// False for one "ha", and nil for anything else.
    private static func isWholeLaugh(_ text: String) -> Bool? {
        func isSign(_ c: Unicode.Scalar) -> Bool { !CharacterSet.letters.contains(c) } // the letters' own signs count as letters there
        let trimmed = text.lowercased().unicodeScalars.drop(while: isSign).reversed().drop(while: isSign).reversed()
        let word = String(String.UnicodeScalarView(trimmed)).replacingOccurrences(of: "-", with: "")
        func fits(_ pattern: NSRegularExpression) -> Bool { pattern.firstMatch(in: word, range: NSRange(word.startIndex..., in: word)) != nil }
        return fits(laugh) ? true : fits(laughApart) && !text.contains("?") ? false : nil
    }

    private static func hasEmoji(_ text: String) -> Bool { text.unicodeScalars.contains { $0.value > 0xFFFF || (0x2190...0x2BFF).contains($0.value) } }

    // MARK: As it is spoken

    private static let words = Nepali.pairs(DevanagariData.spokenWords)
    private static let endings = Nepali.pairs(DevanagariData.spokenEndings)

    /// Nepali as it is spoken, not as in books: "pariraheko" is "parirako". Only a whole word, with no sign inside, as links have.
    private static func spoken(_ text: String) -> String {
        guard let first = text.firstIndex(where: \.isLetter), let last = text.lastIndex(where: \.isLetter) else { return text }
        let word = text[first...last], small = word.lowercased()
        guard word.allSatisfy(\.isLetter), word.dropFirst() == small.dropFirst() else { return text }
        let short = words[small] ?? endings.first { small.count > $0.key.count && small.hasSuffix($0.key) }.map { small.dropLast($0.key.count) + $0.value }
        guard let short else { return text }
        return text[..<first] + (word.first?.isUppercase == true ? short.prefix(1).uppercased() + short.dropFirst() : short) + text[text.index(after: last)...]
    }

    /// Whether there are enough words before the next sign, or the end.
    private static func isLong(_ signs: [Sign]) -> Bool {
        (signs.firstIndex { $0 != .none }.map { $0 + 1 } ?? signs.count) >= longPart
    }

    /// A word, the sign after it, and the quotation marks and brackets that close behind that.
    private static func read(_ word: String) -> (core: String, sign: Sign, end: String) {
        let open = word.reversed().drop { closing.contains($0) }, end = String(word.suffix(word.count - open.count))
        let core = String(open.drop { ".,…।".contains($0) }.reversed()), signs = open.prefix(open.count - core.count)
        if core.isEmpty { return (word, .none, "") }
        if core.last == "?" || core.last == "!" { return (core, .question, end) }
        if signs.isEmpty { return (word, .none, "") }
        if signs.contains(where: { $0 != "," }) { return signs.count == 1 && signs.first == "." && isShort(core) ? (word, .none, "") : (core, .stop, end) }
        return (core, .comma, end)
    }

    /// Dr. and a.m., and a name's first letter.
    private static func isShort(_ word: String) -> Bool {
        let word = word.drop { !$0.isLetter && !$0.isNumber }
        if word.count == 1, let letter = word.first { return letter.isUppercase && letter != "I" }
        return short.contains(word.lowercased()) || word.split(separator: ".").count > 1 && word.split(separator: ".").allSatisfy { $0.count == 1 && $0.first!.isLetter }
    }

    private static func split(_ text: String) -> [(text: String, isWord: Bool)] {
        var pieces: [(text: String, isWord: Bool)] = []
        for letter in text {
            let isWord = !letter.isWhitespace
            if pieces.last?.isWord == isWord { pieces[pieces.count - 1].text.append(letter) } else { pieces.append((String(letter), isWord)) }
        }
        return pieces
    }
}
