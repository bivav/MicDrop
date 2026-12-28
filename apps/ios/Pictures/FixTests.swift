import DictationCore
import SwiftUI
import UIKit
import XCTest

/// Fix, the first of the three dots: it corrects the message and doesn't write other sentences. With a pretend text box and made-up
/// answers (`TryOut`). What OpenAI is asked and which answers are taken: `ProofreadTests`.
@MainActor
final class FixTests: XCTestCase {
    private var box: PretendBox!
    private var host: PretendHost!
    private var model: KeyboardModel!

    override func setUp() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        MadeUpAnswers.wait = 0.05
        MadeUpAnswers.answer = nil
        box = PretendBox()
        host = PretendHost(box)
        model = KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: nil)
        model.host = host
        model.willAppear()
        model.mic = .idle
        model.setStyle(.polish)
    }

    override func tearDown() async throws {
        MadeUpAnswers.answer = nil
        model?.setStyle(.polish)
        model?.willDisappear()
        try LearnedWordsStore.shared()?.clear()
    }

    private func type(_ text: String) {
        for key in text { if key == " " { model.space() } else { model.type(String(key)) } }
        model.textDidChange()
    }

    private func fix() async {
        model.fixTypos()
        XCTAssertTrue(model.isFixing)
        await finish()
    }

    private func finish() async {
        for _ in 0..<300 where model.isFixing { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.isFixing)
        model.textDidChange()
    }

    /// Mistakes go. Shorthand, the words and their order stay: that is what Polish is for.
    func testItCorrectsMistakesAndNothingElse() async {
        type("teh files are here, pls dont wait til 5")
        let asked = MadeUpAnswers.asked
        await fix()
        XCTAssertEqual(box.before, "The files are here, pls don't wait til 5.")
        XCTAssertEqual(MadeUpAnswers.asked, asked + 1)
        XCTAssertNil(model.restyle, "It opens no row")
        XCTAssertEqual(model.style, .polish, "The next dictation is written as before")
        XCTAssertTrue(model.canProofread)
    }

    /// Above Clipboard, so that the suggestions have its room in the bar.
    func testItIsBehindTheThreeDotsAndNotInTheBar() async throws {
        type("i dont know")
        let bar = try show(MicStripView(model: model))
        defer { bar.isHidden = true }
        try await Task.sleep(for: .seconds(0.4))
        XCTAssertNotNil(Self.button(Strings.Strip.more, in: bar))
        XCTAssertNil(Self.button(Strings.Strip.fixSpoken, in: bar))

        model.openMenu()
        let menu = try show(BarMenu(model: model, onClosed: {}))
        defer { menu.isHidden = true }
        try await Task.sleep(for: .seconds(0.8))
        let fix = try XCTUnwrap(Self.button(Strings.Strip.fixSpoken, in: menu))
        let clipboard = try XCTUnwrap(Self.button(Strings.Clipboard.title, in: menu))
        XCTAssertLessThan(fix.accessibilityFrame.midY, clipboard.accessibilityFrame.midY)
        XCTAssertTrue(BarMenu.open(in: 393).contains(CGPoint(x: fix.accessibilityFrame.midX, y: fix.accessibilityFrame.midY)))
        XCTAssertFalse(fix.accessibilityTraits.contains(.notEnabled))
        XCTAssertTrue(fix.accessibilityActivate())
        XCTAssertTrue(model.isFixing)
        XCTAssertFalse(model.isMenuOpen)
        await finish()
        XCTAssertEqual(box.before, "I don't know.")
    }

    /// The dots are all there is to see of it.
    func testTheDotsSayThatItIsFixing() async throws {
        type("i dont know")
        MadeUpAnswers.wait = 1.5
        let bar = try show(MicStripView(model: model))
        defer { bar.isHidden = true }
        model.fixTypos()
        try await Task.sleep(for: .seconds(0.4))
        XCTAssertNotNil(Self.button(Strings.Strip.fixing, in: bar))
        await finish()
        try await Task.sleep(for: .seconds(0.4))
        XCTAssertNil(Self.button(Strings.Strip.fixing, in: bar))
        XCTAssertNotNil(Self.button(Strings.Strip.more, in: bar))
    }

    func testItIsDimmedInTheMenuWhenThereIsNothingToFix() async throws {
        model.textDidChange()
        model.openMenu()
        let menu = try show(BarMenu(model: model, onClosed: {}))
        defer { menu.isHidden = true }
        try await Task.sleep(for: .seconds(0.8))
        let fix = try XCTUnwrap(Self.button(Strings.Strip.fixSpoken, in: menu))
        XCTAssertTrue(fix.accessibilityTraits.contains(.notEnabled))
    }

    /// Its message has the bar, where the open menu would lie over it.
    func testTheMenuClosesWhenTextIsSelected() {
        type("i dont know")
        model.openMenu()
        box.selectedText = "dont"
        model.fixTypos()
        XCTAssertFalse(model.isFixing)
        XCTAssertFalse(model.isMenuOpen)
        XCTAssertEqual(model.mic, .error(Strings.Message.deselectFirst))
    }

    private func show(_ view: some View) throws -> UIWindow {
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.windowLevel = .alert
        window.frame = CGRect(x: 0, y: 0, width: 393, height: KeyboardTheme.totalHeight)
        window.rootViewController = UIHostingController(rootView: view.ignoresSafeArea())
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    /// As VoiceOver finds it.
    private static func button(_ label: String, in thing: NSObject) -> NSObject? {
        if thing.accessibilityLabel == label { return thing }
        let inside = (thing.accessibilityElements ?? []).compactMap { $0 as? NSObject } + ((thing as? UIView)?.subviews ?? [])
        return inside.lazy.compactMap { button(label, in: $0) }.first
    }

    func testUndoBehindTheThreeDotsBringsTheTextBack() async {
        type("i dont know")
        let typed = box.before
        await fix()
        XCTAssertEqual(box.before, "I don't know.")
        model.openMenu()
        XCTAssertTrue(model.canUndo)
        await model.undo()?.value
        XCTAssertEqual(box.before, typed)
        await model.redo()?.value
        XCTAssertEqual(box.before, "I don't know.")
    }

    /// Also what was dictated, pasted or written with another keyboard, on both sides of the cursor.
    func testItCorrectsTheWholeMessage() async {
        box.before = "i dont know"
        box.after = " teh answer"
        model.textDidChange()
        await fix()
        XCTAssertEqual(box.before + box.after, "I don't know the answer.")
    }

    func testTypingStopsIt() async {
        for moment in [20, 450] { // while it reads the message, and while it waits for the answer
            box.before = "i dont know"
            model.textDidChange()
            MadeUpAnswers.wait = 0.6
            model.fixTypos()
            try? await Task.sleep(for: .milliseconds(moment))
            for _ in 0..<100 where box.before != "i dont knowx" {
                model.type("x")
                try? await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertFalse(model.isFixing)
            try? await Task.sleep(for: .milliseconds(900))
            XCTAssertEqual(box.before, "i dont knowx")
        }
    }

    func testAnAnswerThatIsNoCorrectionIsRefused() async {
        type("what is your name")
        let typed = box.before
        MadeUpAnswers.answer = "I'm an assistant, so I don't have a name, but I'm happy to help you with whatever you need today!"
        await fix()
        XCTAssertEqual(box.before, typed)
        XCTAssertEqual(model.mic, .error(Strings.Message.cannotFix))
    }

    func testAGoodTextIsLeftAlone() async {
        type("See you there.")
        await fix()
        XCTAssertEqual(box.before, "See you there.")
        XCTAssertEqual(model.mic, .error(Strings.Message.looksGood))
        model.mic = .idle
        model.openMenu()
        await model.undo()?.value
        XCTAssertEqual(box.before, "See you ", "There is no step for it: Undo takes the last word")
    }

    func testTextThatChangedMeanwhileIsLeftAlone() async {
        type("i dont know")
        MadeUpAnswers.wait = 0.6
        model.fixTypos()
        try? await Task.sleep(for: .milliseconds(450))
        box.before = "something else"
        await finish()
        XCTAssertEqual(box.before, "something else")
        XCTAssertEqual(model.mic, .error(Strings.Message.changedCannotFix))
    }

    /// While it corrects, nothing else changes the text: not the star, not Undo.
    func testNothingElseWritesMeanwhile() async {
        type("i dont know")
        MadeUpAnswers.wait = 0.3
        let asked = MadeUpAnswers.asked
        model.fixTypos()
        model.fixTypos()
        model.openStyles()
        XCTAssertNil(model.restyle)
        model.openMenu()
        XCTAssertFalse(model.isMenuOpen)
        await model.undo()?.value
        await finish()
        XCTAssertEqual(box.before, "I don't know.")
        XCTAssertEqual(MadeUpAnswers.asked, asked + 1)
    }

    func testThereIsNothingToFixInAnEmptyBox() {
        model.textDidChange()
        XCTAssertFalse(model.canProofread)
        model.fixTypos()
        XCTAssertFalse(model.isFixing)
    }

    /// Beside the buttons there is less room for them: a long word gets some from a short one, all are as large, and none is
    /// cut off. When not all can be read, the best stay.
    func testSuggestionsCanBeReadBesideTheButtons() {
        let bar = SuggestionBarView()
        for (width, words, shown) in [(190, ["meeting", "meet", "meetings"], ["meet", "meeting", "meetings"]),
                                      (190, ["the", "to", "that"], ["to", "the", "that"]),
                                      (190, ["something", "sometimes", "somewhere"], ["sometimes", "something"]),
                                      (172, ["gardai", "garda", "gardaichhau"], ["garda", "gardai", "gardaichhau"]),
                                      (119, ["meeting", "meet", "meetings"], ["meet", "meeting"]),
                                      (190, ["understanding", "misunderstanding", "understandable"], ["understanding"])] {
            bar.frame = CGRect(x: 0, y: 0, width: width, height: 44)
            bar.show(words)
            bar.layoutIfNeeded()
            let buttons = bar.subviews.filter { !$0.isHidden && $0.accessibilityLabel != nil }.sorted { $0.frame.minX < $1.frame.minX }
            XCTAssertEqual(buttons.compactMap(\.accessibilityLabel), shown)
            XCTAssertEqual(buttons.last?.frame.maxX ?? 0, CGFloat(width), accuracy: 0.5)
            let labels = buttons.flatMap { $0.subviews.compactMap { $0 as? UILabel } }
            XCTAssertEqual(Set(labels.map(\.font.pointSize)).count, 1, "\(shown)")
            for label in labels { XCTAssertLessThanOrEqual(label.intrinsicContentSize.width, label.bounds.width + 0.5, label.text ?? "") }
            for button in buttons { XCTAssertGreaterThanOrEqual(button.frame.width, Design.Size.touchTarget) }
        }
    }

    /// As typing does. The answer isn't waited for, and there is no message about it.
    func testPickingASuggestionStopsIt() async {
        type("teh files are her")
        MadeUpAnswers.wait = 0.3
        defer { MadeUpAnswers.wait = 0.05 }
        let asked = MadeUpAnswers.asked
        model.fixTypos()
        for _ in 0..<200 where MadeUpAnswers.asked == asked { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(model.isFixing)
        model.pickSuggestion("here")
        XCTAssertFalse(model.isFixing)
        try? await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(box.before, "Teh files are here ")
        XCTAssertEqual(model.mic, .idle)
    }

    /// A word that was swiped can be swapped, or taken back with one backspace.
    func testChangingTheSwipedWordStopsIt() async throws {
        let keys = SwipeLayout.qwerty(rowHeight: 1.4), stops = "hello".utf8.map { keys.centers[Int($0) - 97] }
        var path = zip(stops, stops.dropFirst()).flatMap { a, b in (0..<10).map { step -> SIMD2<Float> in a + (b - a) * (Float(step) / 10) } }
        path.append(try XCTUnwrap(stops.last))
        MadeUpAnswers.wait = 0.3
        defer { MadeUpAnswers.wait = 0.05 }
        for takesBack in [false, true] {
            box.before = ""
            model.textDidChange()
            type("teh files are ")
            model.swipeBegan(on: keys)
            model.swipeEnded(path, path.indices.map { Double($0) * 0.02 })
            model.textDidChange()
            let other = try XCTUnwrap(model.suggestions.first), asked = MadeUpAnswers.asked
            model.fixTypos()
            for _ in 0..<200 where MadeUpAnswers.asked == asked { try? await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(model.isFixing)
            if takesBack { model.backspace() } else { model.pickSuggestion(other) }
            XCTAssertFalse(model.isFixing, takesBack ? "Taken back" : "Swapped")
            try? await Task.sleep(for: .milliseconds(600))
            XCTAssertEqual(model.mic, .idle)
        }
    }
}
