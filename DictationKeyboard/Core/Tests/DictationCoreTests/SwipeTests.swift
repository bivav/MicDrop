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
}
