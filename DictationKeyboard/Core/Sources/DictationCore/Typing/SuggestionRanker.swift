import Foundation

/// What iOS's checker says about the word being typed.
public struct SpellingHints: Equatable, Sendable {
    /// The word is in the dictionary.
    public var isKnown: Bool
    public var corrections: [String]
    public var completions: [String]
    /// Contact names and text replacements that go on from it.
    public var names: [String]

    public init(isKnown: Bool = true, corrections: [String] = [], completions: [String] = [], names: [String] = []) {
        self.isKnown = isKnown
        self.corrections = corrections
        self.completions = completions
        self.names = names
    }
}

/// Picks the three words to show, best first.
public enum SuggestionRanker {
    public static let limit = 3

    /// - Parameter lean: which language the text before is in, from `OwnWords.lean`.
    public static func suggestions(for context: TypingContext, hints: SpellingHints, learned: LearnedWords,
                                   own: OwnWords? = nil, lean: Float = 0) -> [String] {
        guard context.isWord else { return [] }
        return context.partial.isEmpty ? nextWords(context, learned) : wordsFor(context, hints, learned, own, Double(lean))
    }

    // MARK: - The word being typed

    private static func wordsFor(_ context: TypingContext, _ hints: SpellingHints, _ learned: LearnedWords,
                                 _ own: OwnWords?, _ lean: Double) -> [String] {
        let typed = context.partial.lowercased()
        var best: [String: (text: String, score: Double)] = [:]
        func add(_ word: String, _ base: Double, writtenAs text: String? = nil) {
            guard text != nil || !isUnit(word) else { return }
            let key = Words.plain(word).lowercased()
            let score = base + familiarity(key, after: context.previous, learned)
            guard score > (best[key]?.score ?? -.infinity) else { return }
            best[key] = (text ?? learned.text(for: key) ?? (word == key ? CommonWords.written(key) : word), score)
        }
        /// The more letters are still missing, the bigger the leap.
        func leap(_ word: String) -> Double { 0.08 * Double(word.count - typed.count) }

        let trusted = hints.isKnown || learned.uses(of: typed) >= LearnedWords.minUsesWhenUnknown
        if trusted, typed.count > 1 || typed == "i" || typed == "a" { add(typed, 2.6) }

        if let contraction = CommonWords.contractions[typed] {
            add(contraction, CommonWords.ambiguousContractions.contains(typed) ? 2 : 5)
        }

        for (i, word) in hints.completions.prefix(12).enumerated() {
            // "tomorrow's" only once the apostrophe is typed.
            let possessive = word.hasSuffix("'s") && !typed.contains("'") ? 1.5 : 0
            add(word, 2.4 - 0.12 * Double(i) - leap(word) - possessive)
        }
        for word in learned.completions(of: typed) {
            add(word, 2.4 - leap(word) + (own?.contains(word) == true ? 1.2 * lean : 0))
        }
        for word in CommonWords.rank.keys where word.count > typed.count && word.hasPrefix(typed) { add(word, 2.1 - leap(word)) }
        for name in hints.names { add(name, 2.8 - leap(name), writtenAs: name) }

        // After a few letters it is more likely an unfinished word than a mistyped one.
        let early = typed.count < 5 ? 0.5 : 0
        if typed.count > 1 {
            for (i, word) in hints.corrections.prefix(8).enumerated() where !word.contains(" ") {
                let distance = TypoDistance.between(typed, word.lowercased())
                guard distance < 2.2 else { continue }
                // Only an apostrophe or a capital apart (dont, im): surely what was meant.
                add(word, (distance < 0.2 && word.count > 2 ? 5 : 3 - early) - 0.1 * Double(i) - 1.2 * distance)
            }
        }
        if !trusted, typed.count > 2 {
            for word in CommonWords.rank.keys where abs(word.count - typed.count) <= 2 {
                let distance = TypoDistance.between(typed, word, limit: 1.3)
                if distance <= 1.3 { add(word, (distance < 0.2 ? 5 : 2.4 - early) - 1.2 * distance) }
            }
        }
        return best.values.sorted { ($0.score, $1.text) > ($1.score, $0.text) }.prefix(limit)
            .map { matchCase(of: context.partial, $0.text) }
    }

    /// kA, mV, pH: in iOS's dictionary, but not what anyone is writing.
    private static func isUnit(_ word: String) -> Bool {
        word.count < 4 && word.first?.isLowercase == true && word.contains(where: \.isUppercase)
    }

    /// How much this user, and people in general, use the word (here, and at all).
    private static func familiarity(_ word: String, after previous: String?, _ learned: LearnedWords) -> Double {
        var score = 1.5 * CommonWords.commonness(word)
        score += min(1.6, 0.4 * log2(1 + Double(learned.uses(of: word))))
        score += min(2.4, 0.8 * log2(1 + Double(learned.uses(of: word, after: previous))))
        if let previous, let place = CommonWords.following[previous]?.firstIndex(of: word) { score += 1.2 - 0.1 * Double(place) }
        return score
    }

    private static func matchCase(of typed: String, _ word: String) -> String {
        let letters = typed.filter(\.isLetter)
        guard letters.first?.isUppercase == true else { return word }
        if letters.count > 1, letters.allSatisfy(\.isUppercase) { return word.uppercased() }
        return capitalized(word)
    }

    private static func capitalized(_ word: String) -> String {
        // iPhone keeps its own capitals.
        word.contains(where: \.isUppercase) ? word : word.prefix(1).uppercased() + word.dropFirst()
    }

    // MARK: - The next word

    private static func nextWords(_ context: TypingContext, _ learned: LearnedWords) -> [String] {
        var words: [String] = []
        func add(_ more: [String]) {
            for word in more where words.count < limit && !words.contains(where: { $0.lowercased() == word.lowercased() }) {
                words.append(learned.text(for: word.lowercased()) ?? CommonWords.written(word))
            }
        }
        guard let previous = context.previous else {
            add(CommonWords.starters)
            return words.map(capitalized)
        }
        // The user's own habits first, but keep a place for the usual next word until they are well established.
        let own = learned.next(after: previous)
        let usual = CommonWords.following[previous] ?? []
        let habits = own.filter { learned.uses(of: $0, after: previous) >= LearnedWords.minUsesWhenUnknown }
        add(habits)
        add(usual)
        add(own.filter { learned.uses(of: $0) >= LearnedWords.minUsesWhenUnknown })
        add(CommonWords.anywhere.filter { $0 != previous })
        return words
    }
}
