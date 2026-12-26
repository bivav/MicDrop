import DictationCore
import UIKit
import XCTest

/// Undo and Redo behind the three dots, with a pretend box and made-up answers. What is one step: `EditHistoryTests`.
@MainActor
final class UndoTests: XCTestCase {
    private var box: PretendBox!
    private var host: PretendHost!
    private var model: KeyboardModel!

    override func setUp() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        MadeUpAnswers.wait = 0.05
        box = PretendBox()
        host = PretendHost(box)
        model = KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: nil)
        model.host = host
        model.willAppear()
        model.mic = .idle
    }

    override func tearDown() async throws {
        model?.setStyle(.polish)
        model?.willDisappear()
        try LearnedWordsStore.shared()?.clear()
    }

    private func type(_ text: String) {
        for key in text { if key == " " { model.space() } else { model.type(String(key)) } }
        model.textDidChange()
    }

    private func undo() async -> String {
        await model.undo()?.value
        model.textDidChange()
        return box.before
    }

    private func redo() async -> String {
        await model.redo()?.value
        model.textDidChange()
        return box.before
    }

    private func finish() async {
        for _ in 0..<300 where model.restyle?.isWorking == true { try? await Task.sleep(for: .milliseconds(10)) }
        model.textDidChange()
    }

    private func openMenu() {
        model.openMenu()
        XCTAssertTrue(model.isMenuOpen)
    }

    func testTypedWordsGoAndComeBack() async {
        type("see you there")
        openMenu()
        XCTAssertTrue(model.canUndo)
        XCTAssertFalse(model.canRedo)
        var text = await undo()
        XCTAssertEqual(text, "See you ")
        XCTAssertTrue(model.canRedo)
        text = await undo()
        XCTAssertEqual(text, "See ")
        text = await redo()
        XCTAssertEqual(text, "See you ")
        XCTAssertTrue(model.isMenuOpen, "It stays for the next tap")
        type("all")
        XCTAssertFalse(model.isMenuOpen)
        openMenu()
        XCTAssertFalse(model.canRedo)
    }

    func testQuickTapsAreAllDone() async {
        type("one two three four")
        openMenu()
        model.undo()
        model.undo()
        let text = await undo()
        XCTAssertEqual(text, "One ")
    }

    func testDeletedWordsComeBack() async {
        type("see you")
        for _ in 0..<3 { model.deleteWord() }
        XCTAssertEqual(box.before, "")
        openMenu()
        let text = await undo()
        XCTAssertEqual(text, "See you")
    }

    /// The row goes back with the text, so its number and what is chosen fit.
    func testUndoTakesTheRowAlong() async {
        type("can you send me the files from yesterday?")
        let typed = box.before
        model.openStyles()
        model.choose(.shorter)
        await finish()
        let once = box.before
        model.choose(.shorter)
        await finish()
        let twice = box.before
        XCTAssertEqual(Set([typed, once, twice]).count, 3)

        var text = await undo()
        XCTAssertEqual(text, once)
        XCTAssertEqual(model.restyle?.way, .shorter)
        XCTAssertEqual(model.restyle?.versions[.shorter], [once])
        text = await undo()
        XCTAssertEqual(text, typed)
        XCTAssertNotNil(model.restyle)
        XCTAssertNil(model.restyle?.way)
        text = await redo()
        text = await redo()
        XCTAssertEqual(text, twice)
        XCTAssertEqual(model.restyle?.versions[.shorter]?.count, 2)
        model.choose(.raw)
        await finish()
        XCTAssertEqual(box.before, typed)
    }

    func testADictationIsOneStep() async {
        type("hi ram.")
        let live = LiveTyping(line: Silent(), field: box.documentIdentifier, box: { [box] in box },
                              onTyped: { [model] in model?.typedLive($0, of: $1) })
        for heard in ["um", "um so", "um so let's"] { live.hear(heard) }
        let inserted = await model.settle(live, as: "um so let's meet")
        XCTAssertEqual(box.before, "Hi ram. um so let's meet")
        model.offerRestyle(inserted: inserted ?? "", raw: "um so let's meet", as: .raw)
        var text = await undo()
        XCTAssertEqual(text, "Hi ram.")
        XCTAssertNil(model.restyle)
        text = await redo()
        XCTAssertEqual(text, "Hi ram. um so let's meet")
    }

    /// The keyboard sees only the last line, and still puts all of it back.
    func testUndoBringsBackWhatTheAppDoesNotShow() async {
        let message = "hi anna,\nthe meeting is at 5 tomorrow in the big room\nplease bring the slides with you"
        (box.before, box.showsOneLine) = (message, true)
        model.textDidChange()
        model.openStyles()
        model.choose(.polish)
        await finish()
        XCTAssertNotEqual(box.before, message)
        let text = await undo()
        XCTAssertEqual(text, message)
    }

    func testUndoOfAPutRightDictationLeavesWhatWasBeforeIt() async {
        let letter = "Dear Ram, I got the letter that you sent me last week."
        (box.before, box.showsAtMost) = (letter, 30)
        let live = LiveTyping(line: Silent(), field: box.documentIdentifier, box: { [box] in box },
                              onTyped: { [model] in model?.typedLive($0, of: $1) })
        for heard in ["I red", "I red it twice", "I red it twice and then once more"] { live.hear(heard) }
        _ = await model.settle(live, as: "I read it twice and then once more.")
        XCTAssertEqual(box.before, letter + " I read it twice and then once more.")
        for _ in 0..<5 { _ = await undo() }
        XCTAssertEqual(box.before, letter)
    }

    /// Return sent it. Redo would send it again.
    func testNothingIsLeftOfASentMessage() async {
        type("hello")
        model.returnKey()
        box.before = ""
        model.textDidChange()
        openMenu()
        XCTAssertFalse(model.canUndo)
        XCTAssertFalse(model.canRedo)
    }

    /// Only what was typed by hand is learned.
    func testWhatComesBackIsNotTakenForTyped() async throws {
        type("see ")
        box.insertText("a copied text")
        model.typedLive("a copied text", of: UUID()) // as a dictation or a copied text goes in
        _ = await undo()
        let text = await redo()
        XCTAssertEqual(text, "See a copied text")
        XCTAssertEqual(model.typedRun.text, "")
        type(" ok")
        _ = await undo()
        _ = await redo()
        XCTAssertEqual(model.typedRun.text, " ok")
    }

    func testUndoWorksBeforeTheMicIsSetUp() async {
        model.mic = .needsSetup("Add your key")
        type("see you")
        XCTAssertTrue(model.offersMenu)
        let text = await undo()
        XCTAssertEqual(text, "See ")
    }

    func testNothingHappensToOtherText() async {
        type("see you")
        box.before = ""
        model.textDidChange()
        openMenu()
        XCTAssertFalse(model.canUndo)
        var text = await undo()
        XCTAssertEqual(text, "")
        type("ok then")
        box.documentIdentifier = UUID()
        box.before = "ok then"
        model.textDidChange()
        XCTAssertFalse(model.canUndo)
        text = await undo()
        XCTAssertEqual(text, "ok then")
    }

    func testNothingIsKeptFromAPasswordOrAClosedKeyboard() {
        type("see you")
        model.willDisappear()
        model.willAppear()
        model.mic = .idle
        openMenu()
        XCTAssertFalse(model.canUndo)
        model.closeMenu()

        box.isSecureTextEntry = true
        model.textDidChange()
        model.openMenu()
        XCTAssertFalse(model.isMenuOpen)
        type("secret")
        box.isSecureTextEntry = false
        model.textDidChange()
        openMenu()
        XCTAssertFalse(model.canUndo)
    }

    /// The touch belongs to the menu, so no key gets it.
    func testATouchBesideTheMenuOnlyClosesIt() {
        type("see")
        openMenu()
        let menu = OverlayView(BarMenu(model: model, onClosed: {}), isOpen: { [model] in model!.isMenuOpen }, isInside: { BarMenu.open(in: 393).contains($0) }, close: { [model] in model!.closeMenu() })
        menu.frame = CGRect(x: 0, y: 0, width: 393, height: KeyboardTheme.totalHeight)
        menu.layoutIfNeeded()
        for outside in [CGPoint(x: 20, y: 120), CGPoint(x: 370, y: 20), CGPoint(x: 200, y: 240)] {
            XCTAssertTrue(menu.hitTest(outside, with: nil) === menu)
        }
        let undo = BarMenu.open(in: 393)
        XCTAssertFalse(menu.hitTest(CGPoint(x: undo.midX, y: undo.midY), with: nil) === menu)
        menu.touchesBegan([], with: nil)
        XCTAssertFalse(model.isMenuOpen)
        XCTAssertEqual(box.before, "See")
        XCTAssertNil(menu.hitTest(CGPoint(x: 20, y: 120), with: nil), "The keys work again")
    }

    func testTheClipboardIsInTheMenu() {
        openMenu()
        model.openClipboard()
        XCTAssertFalse(model.isMenuOpen)
        XCTAssertEqual(model.mode, .clipboard)
    }

    private final class Silent: LiveLine, @unchecked Sendable {
        @MainActor var onText: (@MainActor (String) -> Void)?
        func open() {}
        func add(_ sound: Data) {}
        func finish() async -> (text: String, isWhole: Bool) { ("", false) }
        func close() {}
    }
}
