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

    func testANameCanBeSwiped() async throws {
        let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "swipe-words", withExtension: "bin"))
        let list = try XCTUnwrap(SwipeWords(contentsOf: file))
        let words = WordSuggester()
        await words.use([.init(input: "omw", text: "On my way!"), .init(input: "kesang", text: "Kesang")])
        let own = await words.swipeHabits(list).words.map(\.text)
        XCTAssertTrue(own.contains("Kesang"))
        XCTAssertFalse(own.contains("On my way!"))
    }
}
