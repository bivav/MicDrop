import DictationCore
import UIKit
import XCTest

/// The clipboard in the keyboard, with a pretend text box and clipboard. What is kept, and how: `ClipboardStoreTests`,
/// `CopyReaderTests` and `ClipDraftTests`.
@MainActor
final class ClipboardTests: XCTestCase {
    private var folder: URL!
    private var suite: String!
    private var clipboard: PretendClipboard!
    private var box: PretendBox!
    private var host: PretendHost!
    private var model: KeyboardModel!

    private var store: ClipboardStore { ClipboardStore(directory: folder) }
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private var recent: [String] { store.list().recent.map(\.text) }
    private var favourites: [String] { store.list().favourites.map(\.text) }
    private func id(_ text: String) throws -> UUID { try XCTUnwrap(store.list().clips.first { $0.text == text }).id }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "clipboard-\(UUID().uuidString)")
        suite = "clipboard-\(UUID().uuidString)"
        clipboard = PretendClipboard()
        box = PretendBox()
        host = PretendHost(box)
        try LearnedWordsStore.shared()?.clear()
        openKeyboard()
    }

    override func tearDown() async throws {
        model.willDisappear()
        await settle()
        try LearnedWordsStore.shared()?.clear()
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    /// iOS makes a new model each time the keyboard opens.
    private func openKeyboard() {
        model?.willDisappear()
        model = KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: nil,
                              clips: Clips(store: store, clipboard: clipboard, reader: CopyReader(boot: "test"), defaults: defaults))
        model.host = host
        model.willAppear()
        model.mic = .idle // without a key it asks for one
    }

    private func turnOn() {
        var settings = AppSettings.load(from: defaults)
        settings.keepsClipboard = true
        settings.save(to: defaults)
        openKeyboard()
    }

    /// Longer than the keyboard takes to look at the clipboard again.
    private func settle(_ seconds: Double = 0.2) async { try? await Task.sleep(for: .seconds(seconds)) }

    /// The panel is open, with these on it, the last one first.
    private func openPanel(with texts: String...) async throws {
        turnOn()
        await settle()
        for (i, text) in texts.enumerated() { try store.take(text, marker: "\(i)", now: Date(timeIntervalSinceNow: Double(i) - 100)) }
        model.openClipboard()
        await settle()
    }

    // MARK: - Keeping

    func testNothingIsReadWhileItIsOff() async {
        clipboard.copy("one")
        openKeyboard()
        await settle()
        XCTAssertEqual(clipboard.reads, 0)
        XCTAssertFalse(model.clips.isOn)
        XCTAssertEqual(recent, [])
    }

    func testNothingIsReadWithoutFullAccess() async {
        host.hasFullAccess = false
        clipboard.copy("one")
        turnOn()
        await settle()
        XCTAssertEqual(clipboard.reads, 0)
        XCTAssertFalse(clipboard.wasAsked)
    }

    func testKeepsTheLastCopyWhenItOpensAndEveryOneMeanwhile() async {
        clipboard.copy(" one\n")
        turnOn()
        await settle()
        XCTAssertEqual(recent, [" one\n"])
        clipboard.copy("two")
        await settle(1.3)
        XCTAssertEqual(recent, ["two", " one\n"])
        XCTAssertEqual(clipboard.reads, 2)
        XCTAssertFalse(clipboard.wasReadOnTheMainThread)
    }

    func testStopsLookingWhenItCloses() async {
        turnOn()
        await settle()
        model.willDisappear()
        clipboard.copy("one")
        await settle(1.3)
        XCTAssertEqual(clipboard.reads, 0)
    }

    func testTurningItOnKeepsWhatIsThereNow() async {
        clipboard.copy("one")
        model.openClipboard()
        model.clips.turnOn()
        await settle()
        XCTAssertTrue(model.clips.isOn && AppSettings.load(from: defaults).keepsClipboard)
        XCTAssertEqual(model.clips.shown?.recent.map(\.start), ["one"])
    }

    func testSaysWhenACopyCouldNotBeRead() async {
        clipboard.isAllowed = false
        clipboard.copy("one")
        turnOn()
        model.openClipboard()
        await settle()
        XCTAssertEqual(model.clips.notice, .notAllowed)
        clipboard.isAllowed = true
        clipboard.copy("two")
        await settle(1.3)
        XCTAssertNil(model.clips.notice)
        XCTAssertEqual(model.clips.shown?.recent.map(\.start), ["two"])
    }

    // MARK: - Panel

    func testATapTypesItExactlyAndGoesBackToTheLetters() async throws {
        box.before = "See "
        try await openPanel(with: "  12 Example  Street\n")
        XCTAssertEqual(model.mode, .clipboard)
        model.typeClip(try id("  12 Example  Street\n"))
        XCTAssertEqual(box.before, "See   12 Example  Street\n")
        XCTAssertEqual(model.mode, .letters)
    }

    func testItTeachesNothing() async throws {
        try await openPanel(with: "zanzibar quokka ")
        model.showLetters()
        for letter in "hello" { model.type(String(letter)) }
        model.space()
        model.openClipboard()
        model.typeClip(try id("zanzibar quokka "))
        for letter in "numbat" { model.type(String(letter)) }
        model.space()
        XCTAssertEqual(box.before, "Hello zanzibar quokka numbat ")
        model.willDisappear()
        await settle(0.5)
        XCTAssertEqual(try LearnedWordsStore.shared()?.load().count, 2)
    }

    /// The keyboard has little memory, and this is a hundred of the longest.
    func testHoldsOnlyTheStartOfLongTexts() async throws {
        let long = String(repeating: "क", count: ClipList.longest)
        try await openPanel(with: long)
        let start = try XCTUnwrap(model.clips.shown?.recent.first?.start)
        XCTAssertTrue(long.hasPrefix(start) && start.count < 500)
        model.typeClip(try id(long))
        XCTAssertEqual(box.before, long)
    }

    func testFavouritesDeleteAndClear() async throws {
        try await openPanel(with: "one", "two", "three")
        model.clips.setFavourite(try id("one"), true)
        await settle()
        XCTAssertEqual(model.clips.shown?.favourites.map(\.start), ["one"])
        XCTAssertEqual(model.clips.shown?.recent.map(\.start), ["three", "two"])
        model.clips.delete(try id("three"))
        await settle()
        XCTAssertEqual(recent, ["two"])
        model.clips.askToClear()
        XCTAssertTrue(model.clips.asksToClear)
        model.clips.clear()
        await settle()
        XCTAssertEqual(favourites, ["one"])
        XCTAssertEqual(model.clips.shown?.recent, [])
        XCTAssertFalse(model.clips.asksToClear)
        model.clips.askToClear()
        XCTAssertFalse(model.clips.asksToClear) // there is nothing to clear
    }

    func testLeavingThePanelIsNoAnswer() async throws {
        try await openPanel(with: "one")
        model.clips.askToClear()
        model.showLetters()
        model.openClipboard()
        await settle()
        XCTAssertFalse(model.clips.asksToClear)
        XCTAssertEqual(recent, ["one"])
    }

    func testTurningItOffKeepsWhatIsThere() async throws {
        try await openPanel(with: "one")
        var settings = AppSettings.load(from: defaults)
        settings.keepsClipboard = false
        settings.save(to: defaults)
        openKeyboard()
        model.openClipboard()
        await settle()
        XCTAssertEqual(model.clips.notice, .off)
        XCTAssertEqual(model.clips.shown?.recent.map(\.start), ["one"])
    }

    // MARK: - Button

    func testTheButtonHidesWhenItsRoomIsNeeded() async throws {
        XCTAssertTrue(model.offersClipboard)
        model.openClipboard()
        XCTAssertFalse(model.offersClipboard) // the bin is there
        model.showLetters()
        XCTAssertTrue(model.offersClipboard)
        model.type("a")
        XCTAssertTrue(model.showsSuggestions && !model.offersClipboard)
        model.showEmoji()
        XCTAssertTrue(model.offersClipboard)
        model.mic = .error("A message")
        XCTAssertFalse(model.offersClipboard)
    }

    func testPasswordBoxesHaveNoneAndCloseIt() async throws {
        try await openPanel(with: "one")
        box.isSecureTextEntry = true
        model.textDidChange()
        XCTAssertEqual(model.mode, .letters)
        XCTAssertFalse(model.offersClipboard || model.hasClipboard)
        model.openClipboard()
        XCTAssertEqual(model.mode, .letters)
        box.isSecureTextEntry = false
        box.textContentType = .newPassword
        model.textDidChange()
        XCTAssertFalse(model.hasClipboard)
        box.textContentType = nil
        model.textDidChange()
        XCTAssertTrue(model.offersClipboard)
    }

    // MARK: - Editing

    private func edit(_ text: String) async throws {
        box.before = "app "
        try await openPanel(with: "other", text)
        model.editClip(try id(text))
        XCTAssertEqual(model.mode, .clipEdit)
    }

    func testTheKeysTypeIntoTheTextAndNowhereElse() async throws {
        try await edit("Meeting at 3")
        model.backspace()
        for key in "4pm" { model.type(String(key)) }
        model.returnKey()
        model.type("o")
        model.type("k")
        model.space()
        model.space()
        XCTAssertEqual(model.draft?.text, "Meeting at 4pm\nOk. ")
        XCTAssertEqual(model.characterBeforeCursor, " ")
        XCTAssertFalse(model.showsSuggestions || model.canSwipe)
        model.showEmoji()
        model.insertEmoji("🎉")
        XCTAssertEqual(model.mode, .emoji)
        model.showLetters()
        XCTAssertEqual(model.mode, .clipEdit)
        model.saveDraft()
        await settle()
        XCTAssertEqual(model.mode, .clipboard)
        XCTAssertNil(model.draft)
        XCTAssertEqual(recent, ["Meeting at 4pm\nOk. 🎉", "other"])
        XCTAssertEqual(model.clips.shown?.recent.map(\.start), ["Meeting at 4pm\nOk. 🎉", "other"])
        model.willDisappear()
        await settle(0.5)
        XCTAssertEqual(box.before, "app ")
        XCTAssertEqual(try LearnedWordsStore.shared()?.load().count, 0)
    }

    func testTheCursorMoves() async throws {
        try await edit("ab")
        model.moveDraftCursor(to: 1)
        model.type("x")
        XCTAssertEqual(model.draft?.text, "axb")
        model.deleteWord()
        XCTAssertEqual(model.draft?.text, "b")
    }

    func testClosingLeavesItAsItWas() async throws {
        try await edit("one")
        model.type("x")
        model.closeDraft()
        XCTAssertEqual(model.mode, .clipboard)
        model.editClip(try id("one"))
        model.type("x")
        openKeyboard()
        await settle()
        XCTAssertEqual(model.mode, .letters)
        XCTAssertEqual(recent, ["one", "other"])
    }

    func testAPasswordBoxEndsItWithoutSaving() async throws {
        try await edit("one")
        model.type("x")
        box.isSecureTextEntry = true
        model.textDidChange()
        XCTAssertEqual(model.mode, .letters)
        XCTAssertNil(model.draft)
        await settle()
        XCTAssertEqual(recent, ["one", "other"])
    }

    /// Two whole lines, as far from the top of the field as from its bottom.
    func testTheFieldShowsWholeLines() async throws {
        try await edit("one\ntwo\nthree\nfour")
        let editor = ClipEditorView(model: model)
        editor.frame = CGRect(x: 0, y: 0, width: 393, height: Design.Size.clipEditor)
        editor.layoutIfNeeded()
        let text = try XCTUnwrap(scrollViews(in: editor).first as? UITextView), field = try XCTUnwrap(text.superview)
        let line = try XCTUnwrap(text.font).lineHeight
        XCTAssertEqual(text.frame.minY, field.bounds.height - text.frame.maxY, accuracy: 0.01)
        XCTAssertEqual(text.frame.minY, Design.Size.clipGap, accuracy: 1)
        XCTAssertEqual(text.bounds.height, 2 * line, accuracy: 1)
        XCTAssertEqual(text.contentOffset.y, 2 * line, accuracy: 1) // the cursor is at the end
    }

    /// iOS 26 blurs what is near the edge of a scroll view.
    func testNothingIsBlurred() async throws {
        guard #available(iOS 26, *) else { throw XCTSkip("needs iOS 26") }
        try await edit("one")
        let views = [ClipEditorView(model: model), ClipPanelView(model: model), EmojiPanelView(model: model), EmojiSearchView(model: model)]
            .flatMap(scrollViews)
        XCTAssertEqual(views.count, 4)
        for view in views {
            XCTAssertTrue([view.topEdgeEffect, view.bottomEdgeEffect, view.leftEdgeEffect, view.rightEdgeEffect].allSatisfy(\.isHidden))
        }
    }

    private func scrollViews(in view: UIView) -> [UIScrollView] {
        view.subviews.flatMap { ($0 as? UIScrollView).map { [$0] } ?? scrollViews(in: $0) }
    }

    func testOnlySpaceIsNotSaved() async throws {
        try await edit("a")
        model.backspace()
        model.space()
        XCTAssertEqual(model.draft?.canBeSaved, false)
        model.saveDraft()
        XCTAssertEqual(model.mode, .clipEdit)
        XCTAssertEqual(recent, ["a", "other"])
    }
}

/// Counts when its text is asked for, which is when iOS asks the user.
private final class PretendClipboard: PhoneClipboard, @unchecked Sendable {
    private let lock = NSLock()
    private var copied: String?, count = 0, allowed = true, readCount = 0, asked = false, onMain = false

    var isAllowed: Bool {
        get { lock.withLock { allowed } }
        set { lock.withLock { allowed = newValue } }
    }
    var reads: Int { lock.withLock { readCount } }
    /// Anything at all, also what iOS doesn't ask about.
    var wasAsked: Bool { lock.withLock { asked } }
    var wasReadOnTheMainThread: Bool { lock.withLock { onMain } }

    func copy(_ text: String?) { lock.withLock { copied = text; count += 1 } }

    var changeCount: Int { lock.withLock { asked = true; return count } }
    var hasStrings: Bool { lock.withLock { copied != nil } }
    func text() -> String? {
        lock.withLock {
            readCount += 1
            if Thread.isMainThread { onMain = true }
            return allowed ? copied : nil
        }
    }
}

@MainActor private final class PretendHost: KeyboardHost {
    let box: PretendBox
    init(_ box: PretendBox) { self.box = box }

    var textDocumentProxy: any UITextDocumentProxy { box }
    var hasFullAccess = true
    var isKeyboardInWindow: Bool { true }
    func attachInputModeSwitch(to button: UIButton) {}
}

/// A text box with the cursor at its end.
@MainActor private final class PretendBox: NSObject, UITextDocumentProxy {
    var before = ""
    var documentContextBeforeInput: String? { before }
    var documentContextAfterInput: String? { nil }
    var selectedText: String? { nil }
    var documentInputMode: UITextInputMode? { nil }
    let documentIdentifier = UUID()
    var hasText: Bool { !before.isEmpty }
    var isSecureTextEntry = false
    var textContentType: UITextContentType! = nil
    var autocapitalizationType = UITextAutocapitalizationType.sentences

    func insertText(_ text: String) { before += text }
    func deleteBackward() { _ = before.popLast() }
    func adjustTextPosition(byCharacterOffset offset: Int) {}
    func setMarkedText(_ markedText: String, selectedRange: NSRange) {}
    func unmarkText() {}
}
