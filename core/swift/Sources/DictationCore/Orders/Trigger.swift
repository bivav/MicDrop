import Foundation

/// "Mic drop, turn this into bullet points": what comes after "mic drop" is an order, not text to type. The same in every app.
public enum Trigger {
    public static let name = "Mic drop"
    /// The speech model listens for them, as for the names of the user. Without the first it writes "make drop" or "Mark drop" now and then.
    /// With that one alone, "Mike dropped the kids" becomes "Mic drop the kids". Tried with `apps/mac/try-speech.sh`.
    public static let hints = [name, "Mike dropped"]

    /// "Let's meet at five. Mic drop, make that formal": the words before it are for the box, and the rest is an order.
    public struct Call: Equatable, Sendable {
        /// Empty when "mic drop" came first.
        public let before: String
        /// The order, with "mic drop" in front, so that a sentence that only names it can be told from one.
        public let sentence: String

        public init(before: String = "", sentence: String) {
            self.before = before
            self.sentence = sentence
        }

        /// "Mic drop" was said on its own, and this is what came next: all of it is the order.
        public init(after heard: String) { self.init(sentence: "Mic drop, " + heard) }
    }

    /// Nil when nobody calls it. A sentence that isn't an order after all is still typed: the AI says so ("dictation").
    public static func call(in heard: String) -> Call? {
        let atStart = heard.firstMatch(of: start)?.range, inside = calls(in: heard, after: atStart?.upperBound ?? heard.startIndex)
        // "Mic drop is great. Mic drop, make this formal": the second one is meant
        if let atStart, !isNamed(heard[atStart.upperBound...]) || !inside.contains(where: \.isPlain) { return Call(sentence: heard) }
        guard let found = inside.first(where: \.isPlain) ?? inside.first else { return nil }
        // "He won the debate, mic drop.": nothing is asked for, so it is typed with the rest
        guard heard[found.end...].contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        return Call(before: heard[..<found.place].trimmingCharacters(in: .whitespacesAndNewlines), sentence: String(heard[found.place...]))
    }

    /// The order after "mic drop" at the start, or nil when it doesn't begin so.
    public static func command(in heard: String) -> String? {
        guard let match = heard.firstMatch(of: start) else { return nil }
        return String(heard[match.range.upperBound...])
    }

    public enum Beginning { case order, words, maybe }

    /// The same while the words still come in: `maybe` until it can't be "mic drop" any more. `whole`: nothing comes after it.
    public static func beginning(of heard: String, whole: Bool) -> Beginning {
        if command(in: heard) != nil { return .order }
        if whole { return .words }
        var said = heard.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let cut = heard.last.map { $0.isLetter || $0.isNumber } ?? true // the last word may still grow
        while let first = said.first, said.count > 1 || !cut, callings.contains(first) || first.allSatisfy({ "um".contains($0) }) || first.allSatisfy({ "uh".contains($0) }) { said.removeFirst() }
        guard let first = said.first, said.count > 1 || !cut else { return .maybe }
        return firsts.contains(first) && (said.count == 1 || said.count == 2 && cut) ? .maybe : .words
    }

    /// Of words that are typed while they are said: what goes in the box for certain. It ends where "mic drop" is called, and before a
    /// last word that may be the beginning of it. For words that don't begin with it.
    public static func words(of heard: String) -> (ready: String, isCalled: Bool) {
        if let call = calls(in: heard, after: heard.startIndex).first { return (String(heard[..<call.place]), true) }
        guard let last = heard.wholeMatch(of: unfinished) ?? heard.wholeMatch(of: unfinishedMisheard) else { return (heard, false) }
        return (String(last.output[1].substring ?? ""), false)
    }

    // MARK: - In the middle

    /// Every place after `from` where it may be called. `isPlain`: a pause before or after it says so.
    private static func calls(in heard: String, after from: String.Index) -> [(place: String.Index, end: String.Index, isPlain: Bool)] {
        // What it is misheard as are common words, so those only count after a pause. When they are no order, the AI says so
        let misheard = heard[from...].matches(of: misheard).filter { match in
            heard[..<match.range.lowerBound].last { !$0.isWhitespace }.map { ".!?;:…।\n".contains($0) } ?? false
        }
        return (heard[from...].matches(of: named) + misheard).sorted { $0.range.lowerBound < $1.range.lowerBound }.compactMap { match in
            let before = heard[..<match.range.lowerBound], rest = heard[match.range.upperBound...]
            if let last = before.last, last.isLetter || last.isNumber || "'’-_@/.".contains(last) { return nil }
            if let next = rest.first, "'’-‐‑_/@".contains(next) || next == "." && rest.dropFirst().first?.isLetter == true { return nil } // "Mic Drop's", "micdrop.app"
            let said = before.reversed().drop(while: \.isWhitespace), pause = said.first.map { ".,!?;:…।\n—–-)\"”".contains($0) } ?? true
            let word = String(said.prefix { $0.isLetter || $0 == "'" || $0 == "’" }.reversed()).lowercased()
            if !pause && (naming.contains(word) || isFirst(word, in: before)) || isNamed(rest) { return nil }
            let isPlain = pause || rest.drop(while: \.isWhitespace).first.map { ",.:;!?…".contains($0) } ?? true
            if !isPlain, heard[match.range].lowercased().hasPrefix("mike") { return nil } // "I saw Mike drop the glass"
            return (match.range.lowerBound, match.range.upperBound, isPlain)
        }
    }

    /// "Download Mic Drop now": the only word of its sentence so far does something with it. "Okay mic drop" calls it.
    private static func isFirst(_ word: String, in before: Substring) -> Bool {
        let sentence = String(before.reversed().prefix { !".,!?;:…।\n".contains($0) }.reversed()).split(whereSeparator: \.isWhitespace)
        return sentence.count == 1 && !callings.contains(word) && !word.allSatisfy { "uhm".contains($0) }
    }

    /// "… is a nice keyboard": it is only talked about.
    private static func isNamed(_ rest: Substring) -> Bool {
        let word = rest.drop { $0.isWhitespace }.prefix { $0.isLetter || $0 == "'" || $0 == "’" }.lowercased()
        // "Mic Drop crashes", "writes", "needs": what it does, and no order
        return talkedAbout.contains(word) || word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") && !word.hasSuffix("us") && !["this", "that's", "that’s", "what's", "what’s", "let's", "let’s", "thanks", "always", "it's", "it’s"].contains(word)
    }

    /// What is plainly "mic drop".
    nonisolated(unsafe) private static let named = try! Regex(#"(?:mic|mc|mick|mik|mike|माइक|माईक|मिक)(?:\s*|[-‐‑])(?:drop|ड्रॉप|ड्राप|ड्रोप|ड्रप)(?![\p{L}\p{M}\p{N}])"#).ignoresCase()
    nonisolated(unsafe) private static let misheard = try! Regex(#"(?:my|make|mark|mac|mack|might|nick)\s+drop(?![\p{L}\p{M}\p{N}])"#).ignoresCase()
    nonisolated(unsafe) private static let unfinished = try! Regex(#"((?:[\s\S]*[\s.,!?;:…।"(—–])?)(?:m|mi|mic|mc|mick|mik|mike|माइक|माईक|मिक)(?:[\s-]+(?:d|dr|dro)?)?"#).ignoresCase()
    nonisolated(unsafe) private static let unfinishedMisheard = try! Regex(#"([\s\S]*[.!?;:…।\n]\s+)(?:my|make|mark|mac|mack|might|nick)(?:\s+(?:d|dr|dro)?)?"#).ignoresCase()

    /// Right before it, without a pause, they say that it is a thing: "he did a mic drop", "in Mic Drop".
    private static let naming: Set = ["a", "an", "the", "this", "that", "his", "her", "my", "your", "our", "their", "its", "another", "one", "every", "each", "no", "any",
                                      "of", "in", "on", "with", "without", "to", "for", "from", "by", "about", "at", "into", "called", "named", "use", "used", "using", "uses",
                                      "like", "love", "try", "is", "was", "are", "be", "or", "real", "total", "big", "says", "say", "said", "saying", "install", "open", "download", "update", "restart", "start", "close", "quit", "launch", "test", "need", "needs", "want", "wants", "new", "via",
                                      "after", "before", "if", "when", "whenever", "while", "until", "than", "as", "because", "think", "thinks", "whether", "does", "did", "can", "will", "how", "why",
                                      "ek", "ye", "yeh", "yo", "एक", "ये", "यह", "यो"]
    private static let talkedAbout: Set = ["is", "isn't", "isn’t", "was", "wasn't", "wasn’t", "has", "had", "does", "doesn't", "doesn’t", "did", "didn't", "didn’t", "are", "were", "will", "won't", "won’t",
                                           "should", "shouldn't", "shouldn’t", "would", "must", "might", "may", "moment", "moments", "app", "keyboard", "and", "or", "hai", "tha", "cha"]

    // MARK: - At the start

    private static let callings: Set = ["hey", "hi", "ok", "okay", "अरे", "हे", "ओके"]
    private static let firsts: Set = ["mic", "mc", "mick", "mik", "mike", "माइक", "माईक", "मिक", "my", "make", "mark", "mac", "mack", "might", "nick", "mid", "big"]

    /// Also what the speech model hears for it now and then ("Make drop.", "My drop,"), but then only when a pause follows.
    /// Only a space or a hyphen stands between the two words, or "Mike, drop the kids at school" would be one. A drop-off is none.
    nonisolated(unsafe) private static let start = try! Regex(
        #"^[\s\p{P}]*(?:(?:hey|hi|ok|okay|um+|uh+|अरे|हे|ओके)[\s\p{P}]+)?"#
            + #"(?:(?:mic|mc|mick|mik|mike|माइक|माईक|मिक)(?:\s*|[-‐‑])(?:drop|ड्रॉप|ड्राप|ड्रोप|ड्रप)(?![\p{L}\p{M}\p{N}]|[-‐‑]\p{L})|मिड्रॉ[पड](?![\p{L}\p{M}])"#
            + #"|(?:my|make|mark|mac|mack|might|nick|mid|big)\s+drop(?=\s*[,.:;!?…]))[\s\p{P}]*"#)
        .ignoresCase()
}
