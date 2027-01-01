import DictationCore
import SwiftUI
import XCTest
@testable import MicDrop

/// The page with the user's own words and the learned ones.
@MainActor
final class DictionaryTests: XCTestCase {
    @Observable final class Words { var names: [String]; init(_ names: [String]) { self.names = names } }
    private struct Page: View {
        @Bindable var words: Words
        let searched: String
        var body: some View { NavigationStack { DictionaryView(names: $words.names, searched: searched) } }
    }

    private var store: LearnedWordsStore!

    override func setUp() async throws {
        store = try XCTUnwrap(LearnedWordsStore.shared(), "sign the app to run locally, so it has its App Group")
        try store.clear()
        for _ in 0..<2 { _ = try store.learn("kasto pashupati meeting", isComplete: true) }
    }

    override func tearDown() async throws { try store.clear() }

    private func show(_ words: Words, searched: String = "") async throws -> UIWindow {
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.windowLevel = .alert
        window.rootViewController = UIHostingController(rootView: Page(words: words, searched: searched))
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(1))
        return window
    }

    func testItShowsBothLists() async throws {
        let window = try await show(Words(["Lumbini", "Kasto"]))
        defer { window.isHidden = true }
        let all = Self.labels(in: window)
        XCTAssertTrue(all.contains("Lumbini") && all.contains("pashupati"), "\(all)")
        XCTAssertFalse(all.contains("kasto"), "It is in your words already")
        XCTAssertFalse(all.contains("meeting"), "English has it")
    }

    /// The field stays open for the next one, a list can be pasted, and a word that was deleted may be learned again.
    func testWordsAreAdded() async throws {
        _ = try store.change { $0.remove("pashupati") }
        let words = Words(["Lumbini"]), window = try await show(words)
        defer { window.isHidden = true }
        let field = try XCTUnwrap(Self.field(in: window))
        XCTAssertTrue(field.becomeFirstResponder())
        UIPasteboard.general.string = "Asha\nPashupati"
        field.paste(nil)
        XCTAssertEqual(field.delegate?.textFieldShouldReturn?(field), false)
        XCTAssertEqual(words.names, ["Asha", "Pashupati", "Lumbini"])
        XCTAssertEqual(field.text, "")
        XCTAssertTrue(field.isFirstResponder)
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(Self.labels(in: window).contains("Asha"))
        XCTAssertEqual(try store.learn("pashupati", isComplete: true).count, 3)
    }

    func testSearchLooksThroughBothLists() async throws {
        let window = try await show(Words(["Kastamandap", "Lumbini"]), searched: " KAST ")
        defer { window.isHidden = true }
        let found = Self.labels(in: window)
        XCTAssertTrue(found.contains("Kastamandap") && found.contains("kasto"), "\(found)")
        XCTAssertFalse(found.contains("Lumbini") || found.contains("pashupati"), "\(found)")
        XCTAssertNil(Self.field(in: window))
    }

    /// The keyboard has a store of its own for the same file.
    func testWhatIsDeletedFromYourWordsIsALearnedOneAgain() async throws {
        let words = Words(["Kasto"]), window = try await show(words)
        defer { window.isHidden = true }
        XCTAssertFalse(Self.labels(in: window).contains("kasto"))
        words.names = []
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(Self.labels(in: window).contains("kasto"))
    }

    private static func field(in view: UIView) -> UITextField? {
        if let field = view as? UITextField, field.placeholder == Strings.Dictionary.field { return field }
        return view.subviews.lazy.compactMap { field(in: $0) }.first
    }

    /// As VoiceOver finds them.
    private static func labels(in thing: NSObject) -> [String] {
        let inside = (thing.accessibilityElements ?? []).compactMap { $0 as? NSObject } + ((thing as? UIView)?.subviews ?? [])
        return [thing.accessibilityLabel].compactMap { $0 } + inside.flatMap { labels(in: $0) }
    }
}
