import Foundation
import Testing
@testable import DictationCore

struct SwipeTests {
    private static let words = SwipeWords(contentsOf: URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().appending(path: "../../../Tools/swipe/SwipeWords.bin"))!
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

    @Test func swearWordsAreNeverGuessed() {
        #expect(!Self.words.all().contains { ["fuck", "shit"].contains($0.lowercased()) })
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
