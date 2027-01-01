import DictationCore
import XCTest

/// The iPhone's own text replacements and names of contacts, as iOS gives them to keyboards.
final class ShortcutTests: XCTestCase {
    private func suggestions(_ typed: String) async -> [String] {
        let words = WordSuggester()
        await words.use([.init(input: "omw", text: "On my way!"), .init(input: "kesang", text: "Kesang")])
        return await words.suggestions(for: TypingContext(before: "I'm " + typed), after: "I'm " + typed, nil) ?? []
    }

    func testAShortcutOffersWhatItStandsForFirst() async {
        let found = await suggestions("omw")
        XCTAssertEqual(found.first, "On my way!")
        XCTAssertLessThanOrEqual(found.count, SuggestionRanker.limit)
    }

    func testAShortcutHasToBeTypedWhole() async {
        let found = await suggestions("om")
        XCTAssertFalse(found.contains("On my way!"))
    }

    func testANameIsFinishedWithItsCapitals() async {
        let found = await suggestions("kesa")
        XCTAssertTrue(found.contains("Kesang"), "\(found)")
    }

    private func list() throws -> SwipeWords {
        let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "swipe-words", withExtension: "bin"))
        return try XCTUnwrap(SwipeWords(contentsOf: file))
    }

    /// The user's own words, from the Dictionary in the app.
    func testAWordOfTheDictionaryIsFinishedAsItIsSpelledThere() async throws {
        let words = WordSuggester(), list = try list()
        func found() async -> [String] { await words.suggestions(for: TypingContext(before: "ask pashup"), after: "ask pashup", list) ?? [] }
        await words.warmUp(names: ["Pashupatinath Temple"])
        let with = await found()
        XCTAssertTrue(with.contains("Pashupatinath"), "\(with)")
        await words.warmUp(names: [])
        let without = await found()
        XCTAssertFalse(without.contains("Pashupatinath"), "\(without)")
    }

    func testAWordOfTheDictionaryCanBeSwiped() async throws {
        let store = try XCTUnwrap(LearnedWordsStore.shared(), "sign the app to run locally, so it has its App Group")
        try store.clear()
        defer { try? store.clear() }
        for _ in 0..<3 { _ = try store.learn("ask kesang now", isComplete: true) } // another spelling
        let words = WordSuggester()
        await words.warmUp(names: ["KeSang"])
        let habits = await words.swipeHabits(try list())
        XCTAssertEqual(habits.words.map(\.text).filter { $0.lowercased() == "kesang" }.first, "KeSang")
        XCTAssertEqual(habits.learned.written("kesang"), "KeSang")
    }

    func testANameCanBeSwiped() async throws {
        let list = try list()
        let words = WordSuggester()
        await words.use([.init(input: "omw", text: "On my way!"), .init(input: "kesang", text: "Kesang")])
        let own = await words.swipeHabits(list).words.map(\.text)
        XCTAssertTrue(own.contains("Kesang"))
        XCTAssertFalse(own.contains("On my way!"))
    }
}
