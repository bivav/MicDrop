import Foundation
import Testing
@testable import DictationCore

struct SwipeTests {
    private static let words = SwipeWords(contentsOf: URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().appending(path: "../../../../shared/data/swipe-words.bin"))!
    private static let decoder = SwipeDecoder(words: words, layout: .qwerty(rowHeight: 1.44))

    /// A finger going through the middle of each letter, `off` key widths too far right and down.
    private func path(_ letters: String, off: SIMD2<Float> = .zero) -> [SIMD2<Float>] {
        let centers = letters.utf8.map { Self.decoder.layout.centers[Int($0) - 97] + off }
        guard centers.count > 1 else { return centers }
        return zip(centers, centers.dropFirst()).flatMap { a, b in
            (0...10).map { a + (b - a) * (Float($0) / 10) }
        }
    }

    private func guesses(_ letters: String, off: SIMD2<Float> = .zero) -> [String] {
        Self.decoder.guesses(for: path(letters, off: off)).map(\.word)
    }

    @Test(arguments: [
        ("the", "the"), ("helo", "hello"), ("dont", "don't"), ("im", "I'm"), ("keyboard", "keyboard"),
        ("tomorow", "tomorrow"), ("nepal", "Nepal"), ("meting", "meeting"), ("thanks", "thanks"),
    ])
    func guessesTheWord(letters: String, word: String) {
        #expect(guesses(letters).first == word, "\(guesses(letters))")
        #expect(guesses(letters, off: SIMD2(0.2, 0.2)).first == word, "\(guesses(letters, off: SIMD2(0.2, 0.2)))")
    }

    @Test func wordsOnTheSamePathComeTogether() {
        #expect(guesses("pit").contains("put"))
        #expect(Set(["to", "too"]).isSubset(of: guesses("to")))
    }

    @Test func aBonusDecidesBetweenCloseWords() {
        let plain = Self.decoder.guesses(for: path("to")).map(\.word)
        let helped = Self.decoder.guesses(for: path("to")) { $0 == "too" ? 8 : 0 }.map(\.word)
        #expect(plain.first == "to")
        #expect(helped.first == "too")
    }

    /// 0.1 s from letter to letter, and `rest` more on the last one.
    private func times(_ path: [SIMD2<Float>], rest: Double = 0) -> [TimeInterval] {
        path.indices.map { Double($0) * 0.01 + ($0 == path.count - 1 ? rest : 0) }
    }

    @Test func aDoubleLetterIsSwipedOnceAndAPauseAsksForIt() {
        let to = path("to")
        #expect(Self.decoder.guesses(for: to, times: times(to)).first?.word == "to")
        #expect(Self.decoder.guesses(for: to, times: times(to, rest: 0.5)).first?.word == "too")
        // A slow swipe, 0.3 s to the O and half a second on it.
        let slowly = to.indices.map { Double($0) * 0.03 + ($0 == to.count - 1 ? 0.5 : 0) }
        #expect(Self.decoder.guesses(for: to, times: slowly).first?.word == "too")
        let bel = path("bel")
        #expect(Self.decoder.guesses(for: bel, times: times(bel)).map(\.word).contains("bell"))
    }

    /// "in" came out as "inn", "it" as "ITT" and "we" as "wee" when the finger rested before lifting.
    @Test(arguments: ["in", "it", "we", "the", "her"])
    func restingBeforeLiftingDoesNotPickARareWord(word: String) {
        let swipe = path(word)
        for rest in [0, 0.3, 0.45, 0.7, 1.2] {
            #expect(Self.decoder.guesses(for: swipe, times: times(swipe, rest: rest)).first?.word == word, "rest \(rest)")
        }
    }

    @Test(arguments: [("of", "off"), ("to", "too"), ("se", "see")])
    func restingStillPicksAnEverydayDoubleLetter(letters: String, word: String) {
        let swipe = path(letters)
        #expect(Self.decoder.guesses(for: swipe, times: times(swipe, rest: 0.7)).first?.word == word)
    }

    /// "What the hell" came out as "What the help".
    @Test func whatTheUserOftenTypesDoesNotOverruleAClearSwipe() {
        var learned = LearnedWords()
        for _ in 0..<60 { learned.learn("can you help me with the shopping, the car and the bus", isComplete: true) }
        for _ in 0..<3 { learned.learn("What the help", isComplete: true) } // the wrong guess, learned
        let habits = SwipeDecoder.familiarity(after: "the", learned: learned)
        for off in [SIMD2<Float>(0, 0), SIMD2(0.2, 0), SIMD2(0.1, -0.2)] {
            let hel = path("hel", off: off)
            let found = Self.decoder.guesses(for: hel, times: times(hel), bonus: habits).map(\.word)
            #expect(found.first == "hell", "\(found)")
        }
        let help = path("help")
        #expect(Self.decoder.guesses(for: help, times: times(help), bonus: habits).first?.word == "help")
    }

    @Test func everydayWordsBeatBookishOnes() {
        #expect(guesses("son").first == "soon")
        #expect(guesses("fel").first == "feel")
        #expect(guesses("prety").first == "pretty")
    }

    @Test func swearWordsAreNeverGuessed() {
        #expect(!Self.words.all().contains { ["fuck", "shit", "retard"].contains($0.lowercased()) })
    }

    @Test func theLeftOutWordsAreLeftOut() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../../tools/swipe/left-out-words.txt")
        let leftOut = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").filter { !$0.hasPrefix("#") }
        #expect(leftOut.count > 5)
        #expect(Set(leftOut.map(String.init)).isDisjoint(with: Self.words.all().map { $0.lowercased() }))
    }

    @Test func oddPathsAreHarmless() {
        #expect(Self.decoder.guesses(for: []).isEmpty)
        _ = Self.decoder.guesses(for: [SIMD2(1, 1)])
        _ = Self.decoder.guesses(for: Array(repeating: SIMD2(5, 2), count: 50))
        _ = Self.decoder.guesses(for: [SIMD2(-40, -40), SIMD2(900, 900)])
        // Back and forth for a long time.
        _ = Self.decoder.guesses(for: (0..<5000).map { SIMD2(Float($0 % 10), Float($0 % 4)) })
    }

    @Test func samplesAreEvenlySpaced() {
        let even = SwipeDecoder.resample([SIMD2(0, 0), SIMD2(0.1, 0), SIMD2(0.1, 0), SIMD2(31, 0)])
        #expect(even.count == SwipeDecoder.points)
        for (i, point) in even.enumerated() { #expect(abs(point.x - Float(i)) < 0.001) }
    }

    @Test func aDamagedWordListIsRefused() throws {
        let data = Self.words.data
        #expect(Self.words.count == 50_000)
        #expect(SwipeWords(Data()) == nil)
        #expect(SwipeWords(Data("SWL1".utf8)) == nil)
        #expect(SwipeWords(Data(data.dropLast())) == nil)
        #expect(SwipeWords(Data(data.prefix(5000))) == nil)
        #expect(SwipeWords(Data("nope".utf8) + data.dropFirst(4)) == nil)
    }

    // MARK: - The user's own words

    @Test func learnedWordsCanBeSwiped() {
        var learned = LearnedWords()
        #expect(!guesses("thikcha").contains("thikcha"))
        learned.learn("ma thikcha", isComplete: true)
        #expect(learned.swipeWords.isEmpty) // once may be a typo
        learned.learn("ma thikcha", isComplete: true)
        let found = Self.decoder.guesses(for: path("thikcha"), extras: learned.swipeWords,
                                         bonus: SwipeDecoder.familiarity(after: "ma", learned: learned))
        #expect(found.first?.word == "thikcha", "\(found)")
    }

    @Test func dictatedWordsCanBeSwipedAfterTwoDictations() {
        var learned = LearnedWords()
        learned.learn("Kasto cha dai, kasto cha", isComplete: true, isDictated: true)
        #expect(learned.swipeWords.isEmpty) // twice in one dictation may be one mishearing
        learned.learn("कस्तो छ? kasto cha", isComplete: true, isDictated: true)
        #expect(Set(learned.swipeWords.map(\.text)) == ["kasto", "cha"])
        #expect(!learned.words.keys.contains { $0.contains("क") })
    }

    @Test func theUsersSpellingBeatsDictations() {
        var learned = LearnedWords()
        for _ in 0..<9 { learned.learn("thik chha ma pani garchhu, that is too much", isComplete: true, isDictated: true) }
        #expect(learned.inTheUsersSpelling().uses(of: "chha") == 9) // nothing else to go by yet
        for _ in 0..<2 { learned.learn("thik cha ma garchu to", isComplete: true) }
        let own = learned.inTheUsersSpelling()
        #expect(own.uses(of: "chha") == 0 && own.uses(of: "garchhu") == 0)
        #expect(own.uses(of: "chha", after: "thik") == 0 && own.uses(of: "ma", after: "chha") == 0)
        #expect(own.uses(of: "cha") == 2 && own.uses(of: "pani") == 9)
        #expect(own.uses(of: "too") == 9) // English: not another spelling of "to"
    }

    @Test func aPauseStillPicksTheUsersOwnDoubleLetter() {
        var learned = LearnedWords()
        for _ in 0..<2 { learned.learn("tyo kinna", isComplete: true) }
        let swipe = path("kina")
        let onTheN = swipe.indices.map { Double($0) * 0.01 + ($0 >= 22 ? 0.6 : 0) }
        #expect(Self.decoder.guesses(for: swipe, times: onTheN, extras: learned.swipeWords).first?.word == "kinna")
    }

    private func written(_ word: String, after messages: [String]) -> String {
        var learned = LearnedWords()
        for message in messages { learned.learn(message, isComplete: true) }
        return learned.knowing(Self.words).written(word)
    }

    /// "Happy Birthday" once, and every swiped "birthday" had a capital.
    @Test func oneCapitalDoesNotChangeAnEverydayWord() {
        #expect(written("birthday", after: ["Happy Birthday"]) == "birthday")
        #expect(written("birthday", after: ["my birthday", "Happy Birthday", "Happy Birthday"]) == "Birthday")
        #expect(written("birthday", after: ["Happy Birthday", "Happy Birthday", "my birthday", "her birthday"]) == "birthday")
        #expect(written("what", after: ["say WHAT", "say WHAT", "say WHAT"]) == "what")
    }

    @Test func namesKeepTheirCapitals() {
        #expect(written("asha", after: ["ask Asha"]) == "Asha")
        #expect(written("asha", after: ["ask Asha", "Asha is here", "ask ASHA"]) == "Asha")
        #expect(written("asha", after: ["ask asha", "ask asha", "ask Asha"]) == "asha")
        #expect(written("ktm", after: ["in KTM"]) == "KTM")
        #expect(written("ktm", after: ["in KTM", "in KTM", "in Ktm"]) == "KTM")
        #expect(written("Nepal", after: ["in nepal"]) == "Nepal")
        #expect(written("Nepal", after: ["in nepal", "from nepal"]) == "nepal")
        #expect(written("will", after: ["ask Will", "ask Will"]) == "Will")
    }

    @Test func anEverydayWordIsNotSwipedWithACapital() {
        var learned = LearnedWords()
        learned.learn("Happy Birthday", isComplete: true)
        learned.learn("Birthday is soon", isComplete: true)
        #expect(learned.knowing(Self.words).swipeWords.map(\.text) == ["birthday"])
    }

    /// Before capitals were counted, the last one used stuck.
    @Test func capitalsLearnedBeforeTheyWereCountedAreCorrected() throws {
        let old = #"{"words":{"birthday":{"text":"Birthday","uses":30,"last":1},"asha":{"text":"Asha","uses":3,"last":1}},"pairs":{},"messages":1}"#
        let learned = try JSONDecoder().decode(LearnedWords.self, from: Data(old.utf8)).knowing(Self.words)
        #expect(learned.written("birthday") == "birthday")
        #expect(learned.written("asha") == "Asha")
    }

    @Test func dictationKeepsTypedCapitals() {
        var learned = LearnedWords()
        learned.learn("ask asha", isComplete: true)
        learned.learn("ask Asha", isComplete: true, isDictated: true)
        #expect(learned.written("asha") == "asha")
    }

    @Test func wordsLearnedBeforeDictationCountedStillLoad() throws {
        let old = #"{"words":{"cha":{"text":"cha","uses":3,"last":1}},"pairs":{},"messages":1}"#
        let learned = try JSONDecoder().decode(LearnedWords.self, from: Data(old.utf8))
        #expect(learned.words["cha"]?.typed == 3)
    }

    @Test func theWordsBeforeTellTheLanguage() {
        var learned = LearnedWords()
        for _ in 0..<2 { learned.learn("malai kina bhok lagyo timi kasto chau", isComplete: true, isDictated: true) }
        let own = OwnWords(learned, notIn: Self.words)
        #expect(own.contains("kina") && !own.contains("the"))
        #expect(own.lean(before: "malai bhok ") > 0.5)
        #expect(own.lean(before: "I was going to ") < -0.5)
        #expect(own.lean(before: "") == 0)
        #expect(OwnWords(LearnedWords(), notIn: Self.words).lean(before: "I was going to ") == 0)
        func first(_ letters: String, after before: String) -> String? {
            Self.decoder.guesses(for: path(letters, off: SIMD2(0.15, 0)), extras: learned.swipeWords, bonus: SwipeDecoder.familiarity(
                after: TypingContext(before: before).previous, learned: learned, own: own, lean: own.lean(before: before))).first?.word
        }
        func suggested(_ typed: String, after before: String) -> [String] {
            SuggestionRanker.suggestions(for: TypingContext(before: before + typed),
                                         hints: SpellingHints(isKnown: false, completions: ["kind", "kindly", "king", "kinds"]),
                                         learned: learned, own: own, lean: own.lean(before: before))
        }
        #expect(suggested("kin", after: "timi malai ").first == "kina")
        #expect(suggested("kin", after: "that was very ").first == "kind")
        #expect(!suggested("kin", after: "that was very ").contains("kina"))
        #expect(first("kina", after: "malai bhok lagyo ") == "kina")
        #expect(first("kinda", after: "I was going to ") == "kinda")
    }

    @Test func aWordInBothListsIsGuessedOnce() {
        let found = Self.decoder.guesses(for: path("helo"), extras: [.init("Hello")!]).map { $0.word.lowercased() }
        #expect(found.filter { $0 == "hello" }.count == 1)
    }

    @Test func onlyPlainWordsCanBeSwiped() {
        #expect(SwipeDecoder.ExtraWord("O'Brien") != nil)
        for word in ["", "a", "aaa", "cafés", "नमस्ते", "two words", "x2", String(repeating: "ab", count: 30)] {
            #expect(SwipeDecoder.ExtraWord(word) == nil, "\(word)")
        }
    }

    // MARK: - Swipe or tap

    /// Moves right at `speed` key widths a second for `distance`, 120 samples a second.
    private func isSwipe(distance: Float, speed: Float, sinceLetter: TimeInterval? = nil, rest: TimeInterval = 0) -> Bool {
        var detector = SwipeDetector(at: .zero, time: 10, lastLetter: sinceLetter.map { 10 - $0 })
        for i in 0...Int(distance / speed * 120) {
            let time = Double(i) / 120
            _ = detector.move(to: SIMD2(Float(time) * speed, 0), time: 10 + rest + time)
        }
        _ = detector.move(to: SIMD2(distance, 0), time: 10 + rest + Double(distance / speed))
        return detector.isSwipe
    }

    @Test func aQuickSlideIsASwipe() {
        #expect(isSwipe(distance: 3, speed: 8))
        #expect(isSwipe(distance: 1.2, speed: 4))
    }

    @Test func aTapThatSlidIsNot() {
        #expect(!isSwipe(distance: 0.8, speed: 20))
        #expect(!isSwipe(distance: 3, speed: 1)) // slowly over to another key
        #expect(!isSwipe(distance: 3, speed: 8, rest: 0.6)) // held first
    }

    @Test func rightAfterALetterItHasToGoFarther() {
        #expect(!isSwipe(distance: 2, speed: 25, sinceLetter: 0.08))
        #expect(!isSwipe(distance: 1.5, speed: 10, sinceLetter: 0.1))
        #expect(isSwipe(distance: 5, speed: 10, sinceLetter: 0.1)) // half a second later it is one
        #expect(isSwipe(distance: 2, speed: 8, sinceLetter: 1))
    }
}
