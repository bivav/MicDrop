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
        let pieces = split(text), words = pieces.filter(\.isWord).map { read($0.text) }
        var result = "", place = 0, sinceGap = 0, hasGap = false
        for piece in pieces {
            guard piece.isWord else { result += piece.text; continue }
            let word = words[place]
            place += 1
            sinceGap += 1
            result += word.core
            let isLast = place == words.count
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
