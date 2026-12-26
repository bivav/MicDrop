import DictationCore
import UIKit
import XCTest

/// Fix, left of the star: it corrects the message and doesn't write other sentences. With a pretend text box and made-up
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

    /// Beside four buttons there is less room for them: a long word gets some from a short one, all are as large, and none is
    /// cut off. When not all can be read, the best stay.
    func testSuggestionsCanBeReadBesideFourButtons() {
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
}
