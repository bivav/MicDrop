import UIKit
import DictationCore

/// Finds word suggestions on its own queue, so typing never waits for them. Everything stays on the phone.
actor WordSuggester {
    /// One per process: making the checker and its first lookup take about 0.7 s, once.
    static let shared = WordSuggester()

    /// The user's contact names and text replacements, as iOS gives them to keyboards.
    struct Shortcut: Sendable {
        /// Lowercased.
        let input: String
        let text: String
    }

    private let queue = DispatchSerialQueue(label: "com.bivav.dictation.suggestions", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private lazy var checker = SpellChecker()
    private var shortcuts: [Shortcut] = []
    /// The user's own words, from the Dictionary in the app.
    private var names: [String] = [] { didSet { typable = nil; swipeWords = nil; own = nil; spelled = nil } }
    /// Those of them that can be typed.
    private var typable: [String]?
    private var learned = LearnedWords() { didSet { swipeWords = nil; own = nil; spelled = nil } }
    /// Tells the user's other language from English.
    private var own: OwnWords?
    private var swipeWords: [SwipeDecoder.ExtraWord]?
    /// `learned`, with everyday words spelled as usual.
    private var spelled: LearnedWords?

    /// Loads everything before the first key needs it. Reads the learned words again each time, since the app
    /// can change them.
    func warmUp(names: [String] = []) {
        self.names = names
        learned = ((try? LearnedWordsStore.shared()?.load()) ?? LearnedWords()).inTheUsersSpelling()
        _ = checker.hints(for: "warm")
    }

    func use(_ shortcuts: [Shortcut]) {
        self.shortcuts = shortcuts
        swipeWords = nil
    }

    /// What a swipe needs to know about the user.
    struct SwipeHabits: Sendable {
        var learned = LearnedWords()
        /// The user's own words and contact names, which the word list may lack.
        var words: [SwipeDecoder.ExtraWord] = []
        var own: OwnWords?
    }

    func swipeHabits(_ list: SwipeWords) -> SwipeHabits {
        let learned = spelledWords(list)
        let words = swipeWords ?? learned.swipeWords + (typedNames(list) + shortcuts.filter { $0.text.lowercased() == $0.input }.map(\.text))
            .compactMap { SwipeDecoder.ExtraWord($0) }
        swipeWords = words
        return SwipeHabits(learned: learned, words: words, own: ownWords(list))
    }

    private func spelledWords(_ list: SwipeWords) -> LearnedWords {
        let words = spelled ?? learned.knowing(list).spelled(as: typedNames(list))
        spelled = words
        return words
    }

    private func typedNames(_ list: SwipeWords) -> [String] {
        let words = typable ?? SpokenNames.typed(names, notIn: list)
        typable = words
        return words
    }

    private func ownWords(_ list: SwipeWords) -> OwnWords {
        let words = own ?? OwnWords(spelledWords(list), notIn: list)
        own = words
        return words
    }

    /// Best first; nil when a newer key made this lookup pointless before it began.
    func suggestions(for context: TypingContext, after text: String, _ list: SwipeWords?) -> [String]? {
        guard !Task.isCancelled else { return nil }
        let typed = context.partial.lowercased()
        var hints = SpellingHints()
        var replacement: [String] = []
        if context.isWord, !typed.isEmpty {
            hints = checker.hints(for: context.partial)
            hints.names = list.map(typedNames)?.filter { $0.lowercased().hasPrefix(typed) } ?? []
            for shortcut in shortcuts where shortcut.input.hasPrefix(typed) {
                if shortcut.text.lowercased() == shortcut.input { hints.names.append(shortcut.text) }
                else if shortcut.input == typed { replacement = [shortcut.text] } // omw → On my way!
            }
        }
        let own = list.map(ownWords)
        let words = SuggestionRanker.suggestions(for: context, hints: hints, learned: list.map(spelledWords) ?? learned,
                                                 own: own, lean: own?.lean(before: String(text.dropLast(context.partial.count))) ?? 0)
        return Array((replacement + words.filter { !replacement.contains($0) }).prefix(SuggestionRanker.limit))
    }

    /// Counts the words of a message the user typed or dictated.
    func learn(_ message: String, isComplete: Bool, isDictated: Bool = false) {
        // Without Full Access, or while the phone is locked, there is nowhere to keep them: skip.
        if let updated = try? LearnedWordsStore.shared()?.learn(message, isComplete: isComplete, isDictated: isDictated) {
            learned = updated.inTheUsersSpelling()
        }
    }
}

/// `UITextChecker` away from the main thread. The SDK marks the whole of UIKit as main-actor, but a lookup can
/// take tens of milliseconds, which would make keys lag. This checker is made, used and kept on one serial
/// queue only (7,000 lookups in a row there gave the same answers every time).
private struct SpellChecker {
    @objc private protocol Methods {
        @objc(rangeOfMisspelledWordInString:range:startingAt:wrap:language:)
        func misspelledRange(in string: String, range: NSRange, startingAt: Int, wrap: Bool, language: String) -> NSRange
        @objc(guessesForWordRange:inString:language:)
        func guesses(for range: NSRange, in string: String, language: String) -> [String]?
        @objc(completionsForPartialWordRange:inString:language:)
        func completions(for range: NSRange, in string: String, language: String) -> [String]?
    }

    private let methods: any Methods
    private let language: String

    init() {
        let checker = (NSClassFromString("UITextChecker") as! NSObject.Type).init()
        methods = unsafeBitCast(checker, to: (any Methods).self)
        let preferred = Locale.preferredLanguages.first?.replacingOccurrences(of: "-", with: "_") ?? ""
        let known = ["en_US", "en_GB", "en_AU", "en_CA", "en_IN", "en_NZ", "en_SG", "en_ZA"]
        language = known.contains(preferred) ? preferred : "en_US"
    }

    func hints(for word: String) -> SpellingHints {
        let range = NSRange(location: 0, length: (word as NSString).length)
        let isKnown = methods.misspelledRange(in: word, range: range, startingAt: 0, wrap: false,
                                              language: language).location == NSNotFound
        return SpellingHints(isKnown: isKnown,
                             corrections: isKnown ? [] : methods.guesses(for: range, in: word, language: language) ?? [],
                             completions: methods.completions(for: range, in: word, language: language) ?? [])
    }
}
