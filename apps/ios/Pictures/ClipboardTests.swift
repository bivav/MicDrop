import DictationCore
import UIKit
import XCTest
@testable import MicDrop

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

    /// iOS asks once, and then never again until the user was in its settings.
    func testAfterOneQuestionNothingIsReadUntilTheUserWasInTheSettings() async {
        clipboard.asks = true
        clipboard.copy("one")
        turnOn()
        model.openClipboard()
        await settle()
        XCTAssertEqual(model.clips.notice, .notAllowed)
        clipboard.copy("two")
        await settle(1.3)
        openKeyboard()
        await settle()
        XCTAssertEqual(clipboard.reads, 1)
        XCTAssertEqual(model.clips.notice, .notAllowed)
        PasteAccess(defaults: defaults).openedSettings()
        clipboard.asks = false
        openKeyboard()
        model.openClipboard()
        await settle()
        XCTAssertNil(model.clips.notice)
        XCTAssertEqual(model.clips.shown?.recent.map(\.start), ["two"])
        clipboard.copy("three")
        await settle(1.3)
        XCTAssertEqual(recent, ["three", "two"])
    }

    // MARK: - The tab in the app

    private func app() -> Copies { Copies(store: store, clipboard: clipboard, reader: CopyReader(boot: "test"), defaults: defaults) }

    /// What the button in the tab starts: the way to the settings and back.
    func testTheAppSeesWhetherItWasFixed() async {
        clipboard.asks = true
        clipboard.copy("one")
        turnOn()
        await settle()
        let copies = app()
        XCTAssertTrue(copies.isAsked)
        await copies.look()
        copies.becameActive()
        await settle()
        XCTAssertEqual(clipboard.reads, 1) // it only shows how to fix it
        copies.goesToSettings()
        clipboard.asks = false
        copies.becameActive()
        await settle()
        XCTAssertFalse(copies.isAsked)
        XCTAssertEqual(copies.recent.map(\.text), ["one"])
        XCTAssertEqual(clipboard.reads, 2)
        XCTAssertFalse(clipboard.wasReadOnTheMainThread)
    }

    /// Allowed in the iPhone's settings without that button.
    func testOpeningClipboardSeesThatItWasAllowed() async {
        clipboard.asks = true
        clipboard.copy("one")
        turnOn()
        await settle()
        clipboard.asks = false
        clipboard.copy("two")
        await settle(1.3)
        XCTAssertEqual(clipboard.reads, 1)
        model.openClipboard()
        await settle()
        XCTAssertNil(model.clips.notice)
        XCTAssertEqual(model.clips.shown?.recent.map(\.start), ["two"])
        clipboard.copy("three")
        await settle(1.3)
        XCTAssertEqual(recent, ["three", "two"])

        PasteAccess(defaults: defaults).isAsked = true
        model.willDisappear()
        clipboard.copy("four")
        let copies = app()
        await copies.look() // another page is shown
        XCTAssertTrue(copies.isAsked)
        await copies.look(isOpening: true)
        XCTAssertFalse(copies.isAsked)
        XCTAssertEqual(copies.recent.map(\.text), ["four", "three", "two"])
    }

    func testTheAppTurnsItOnAndOff() async {
        clipboard.copy("one")
        let copies = app()
        await copies.look()
        XCTAssertFalse(copies.isOn)
        XCTAssertEqual(clipboard.reads, 0)
        copies.turn(on: true)
        await settle()
        XCTAssertTrue(copies.isOn && AppSettings.load(from: defaults).keepsClipboard)
        XCTAssertEqual(copies.recent.map(\.text), ["one"])
        copies.turn(on: false)
        clipboard.copy("two")
        await copies.look()
        XCTAssertEqual(copies.recent.map(\.text), ["one"]) // what is there stays
        XCTAssertFalse(AppSettings.load(from: defaults).keepsClipboard)
    }

    func testTheAppChangesWhatIsKept() throws {
        for (i, text) in ["one", "two", "three"].enumerated() { try store.take(text, marker: "\(i)", now: Date(timeIntervalSinceNow: Double(i) - 100)) }
        let copies = app()
        XCTAssertEqual(copies.recent.map(\.text), ["three", "two", "one"])
        copies.setFavourite(copies.recent[2], true)
        XCTAssertEqual(copies.favourites.map(\.text), ["one"])
        copies.delete(copies.recent[0])
        XCTAssertEqual(recent, ["two"])
        copies.clear()
        XCTAssertEqual(recent, [])
        XCTAssertEqual(favourites, ["one"])
        copies.setFavourite(copies.favourites[0], false)
        XCTAssertEqual(copies.recent.map(\.text), ["one"])
        copies.clear()
        XCTAssertFalse(copies.canClear)
        let damaged = folder.appending(path: "clips.damaged-1.json")
        try Data("one".utf8).write(to: damaged)
        copies.reload()
        XCTAssertTrue(copies.canClear)
        copies.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: damaged.path) || copies.canClear)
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
        XCTAssertTrue(model.clips.canClear)
        let damaged = folder.appending(path: "clips.damaged-1.json")
        try Data("one".utf8).write(to: damaged)
        model.clips.clear()
        await settle()
        XCTAssertFalse(FileManager.default.fileExists(atPath: damaged.path))
        XCTAssertEqual(favourites, ["one"])
        XCTAssertEqual(model.clips.shown?.recent, [])
        XCTAssertFalse(model.clips.canClear) // there is nothing left to clear
        model.clips.clear()
        await settle()
        XCTAssertEqual(favourites, ["one"])
    }

    func testWhatATextIs() {
        for text in ["See you at 5 then, by the door", "one\ntwo", "https://example.com and more"] { XCTAssertEqual(ClipKind.of(text), .text, text) }
        for text in ["Gate 14", "2026-12-26", " 48213 "] { XCTAssertEqual(ClipKind.of(text), .short, text) }
        XCTAssertEqual(ClipKind.of("https://www.example.com/menu?table=4"), .link(site: "example.com", rest: "/menu?table=4"))
        XCTAssertEqual(ClipKind.of("www.example.com/"), .link(site: "example.com", rest: ""))
        XCTAssertEqual(ClipKind.of("sam@example.com"), .email)
        for text in ["+977 1 555 0142", "984-155-0142"] { XCTAssertEqual(ClipKind.of(text), .phone, text) }
        XCTAssertEqual(ClipKind.of("#FF5C8A"), .color(0xFF5C8A))
    }

    func testTheAppGivesATextAName() async throws {
        try store.take("12 Example Street, Kathmandu", marker: "1", now: Date(timeIntervalSinceNow: -100))
        let copies = app()
        copies.setName(copies.recent[0], "Home address")
        XCTAssertEqual(copies.favourites.map(\.name), ["Home address"])
        copies.save("sam@example.com", name: "Mail")
        XCTAssertEqual(copies.favourites.map(\.name), ["Mail", "Home address"])
        XCTAssertFalse(copies.isOn) // also without keeping copies
        openKeyboard()
        model.openClipboard()
        await settle()
        XCTAssertEqual(model.clips.shown?.favourites.map(\.name), ["Mail", "Home address"])
        model.typeClip(try id("12 Example Street, Kathmandu"))
        XCTAssertEqual(box.before, "12 Example Street, Kathmandu") // never its name
    }

    func testANameIsAboveItsText() throws {
        var list = ClipList()
        list.save("one", name: "", now: Date())
        let plain = Clips.Item(try XCTUnwrap(list.favourites.first))
        list.save("one", name: "Home address", now: Date())
        let named = Clips.Item(try XCTUnwrap(list.favourites.first))
        XCTAssertGreaterThan(ClipCard.height(of: named, width: 170), ClipCard.height(of: plain, width: 170))
        XCTAssertNotEqual(plain, named)
    }

    /// As high as their texts, though never higher than four lines, nor too low to hit.
    func testCardsAreAsHighAsTheirTexts() async throws {
        try await openPanel(with: String(repeating: "word ", count: 200), "Can you send me the address when", "ok")
        let heights = try XCTUnwrap(model.clips.shown?.recent).map { ClipCard.height(of: $0, width: 170) }
        XCTAssertEqual(try XCTUnwrap(heights.first), 44, accuracy: 1)
        XCTAssertEqual(heights, heights.sorted())
        XCTAssertEqual(Set(heights).count, 3)
        XCTAssertLessThan(try XCTUnwrap(heights.last), 100)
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
        XCTAssertTrue(model.offersMenu)
        model.openClipboard()
        XCTAssertFalse(model.offersMenu) // the bin is there
        model.showLetters()
        XCTAssertTrue(model.offersMenu)
        model.type("a")
        XCTAssertTrue(model.showsSuggestions && model.offersMenu) // Undo is wanted while typing
        model.showEmoji()
        XCTAssertTrue(model.offersMenu)
        model.mic = .error("A message")
        XCTAssertFalse(model.offersMenu)
    }

    func testPasswordBoxesHaveNoneAndCloseIt() async throws {
        try await openPanel(with: "one")
        box.isSecureTextEntry = true
        model.textDidChange()
        XCTAssertEqual(model.mode, .letters)
        XCTAssertFalse(model.offersMenu || model.hasClipboard)
        model.openClipboard()
        XCTAssertEqual(model.mode, .letters)
        box.isSecureTextEntry = false
        box.textContentType = .newPassword
        model.textDidChange()
        XCTAssertFalse(model.hasClipboard)
        box.textContentType = nil
        model.textDidChange()
        XCTAssertTrue(model.offersMenu)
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

    /// Without keys there is nothing to type with, so all of them come.
    func testTheKeysComeToEditIt() async throws {
        let group = UserDefaults.appGroup ?? .standard, before = AppSettings.load(from: group)
        defer { before.save(to: group) }
        var settings = before
        settings.withoutKeys = true
        settings.save(to: group)
        try await openPanel(with: "one")
        XCTAssertTrue(model.isBare)
        model.editClip(UUID())
        XCTAssertTrue(model.isBare, "there is no such text")
        model.editClip(try id("one"))
        XCTAssertEqual(model.mode, .clipEdit)
        XCTAssertFalse(model.isBare)
        model.closeDraft()
        model.showLetters()
        XCTAssertTrue(model.hasKeysOpen, "until they are put away")
        model.tapKeys()
        XCTAssertTrue(model.isBare)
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
        editor.frame = CGRect(x: 0, y: 0, width: 393, height: KeyboardTheme.editorHeight)
        editor.layoutIfNeeded()
        let text = try XCTUnwrap(scrollViews(in: editor).first as? UITextView), field = try XCTUnwrap(text.superview)
        let line = try XCTUnwrap(text.font).lineHeight
        XCTAssertEqual(text.frame.minY, field.bounds.height - text.frame.maxY, accuracy: 0.01)
        XCTAssertGreaterThan(text.frame.minY, 3)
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
final class PretendClipboard: PhoneClipboard, @unchecked Sendable {
    private let lock = NSLock()
    private var copied: String?, count = 0, asking = false, readCount = 0, asked = false, onMain = false

    /// iOS asks about every copy, and the user says no.
    var asks: Bool {
        get { lock.withLock { asking } }
        set { lock.withLock { asking = newValue } }
    }
    var reads: Int { lock.withLock { readCount } }
    /// Anything at all, also what iOS doesn't ask about.
    var wasAsked: Bool { lock.withLock { asked } }
    var wasReadOnTheMainThread: Bool { lock.withLock { onMain } }

    func copy(_ text: String?) { lock.withLock { copied = text; count += 1 } }

    var changeCount: Int { lock.withLock { asked = true; return count } }
    var hasStrings: Bool { lock.withLock { copied != nil } }
    func text() -> CopyRead {
        lock.withLock {
            readCount += 1
            if Thread.isMainThread { onMain = true }
            return CopyRead(text: asking ? nil : copied, wasAsked: asking)
        }
    }
}
