import DictationCore
import WebKit
import XCTest

/// "Mic drop, …" from the mic to the text in the box, with a tone for a microphone, a pretend box and made-up answers. What counts as an
/// order, and what OpenAI is asked: `SpokenOrderTests` of the logic, `OrderRequestTests`.
@MainActor final class SaidOrderTests: XCTestCase {
    private let view = UIView()
    private let folder = FileManager.default.temporaryDirectory.appending(path: "orders-\(UUID().uuidString)")
    private var box: PretendBox!
    private var host: PretendHost!
    private var model: KeyboardModel!
    private var history: HistoryStore!
    private var saved: ClipboardStore!
    private var earlier: AppSettings!
    private var defaults: UserDefaults { .appGroup ?? .standard }

    override func setUp() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        earlier = AppSettings.load(from: defaults)
        AppSettings().save(to: defaults)
        MadeUpAnswers.wait = 0.05
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first)
        window.addSubview(view)
        let recorder = WebAudioRecorder(hostView: view)
        recorder.webView.configuration.userContentController.addUserScript(WKUserScript(source: """
        navigator.mediaDevices.getUserMedia = async () => {
          const audio = new AudioContext(), sound = audio.createOscillator(), out = audio.createMediaStreamDestination();
          sound.connect(out); sound.start(); return out.stream;
        };
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        await recorder.prepare()
        box = PretendBox()
        host = PretendHost(box)
        history = HistoryStore(directory: folder)
        saved = ClipboardStore(directory: folder.appending(path: "saved"))
        model = KeyboardModel(recorder: recorder, history: history, clips: Clips(store: saved, clipboard: PretendClipboard()))
        model.host = host
        model.willAppear()
        model.mic = .idle // without a key it asks for one
    }

    override func tearDown() async throws {
        TryOut.says = nil
        MadeUpAnswers.isOffline = false
        MadeUpAnswers.wait = 0.05
        model?.willDisappear()
        earlier?.save(to: defaults)
        view.removeFromSuperview()
        try? FileManager.default.removeItem(at: folder)
        try LearnedWordsStore.shared()?.clear()
    }

    private func start(_ words: String) async throws {
        for _ in 0..<50 where model.mic != .idle { try await Task.sleep(for: .milliseconds(100)) }
        TryOut.says = words
        MadeUpAnswers.asked = 0
        MadeUpAnswers.question = ""
        model.tapMic()
        for _ in 0..<80 { if case .recording = model.mic { break }; try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .seconds(0.9))
        model.tapMic()
    }

    /// What the strip says at the end, if anything.
    @discardableResult private func say(_ words: String) async throws -> String? {
        try await start(words)
        for _ in 0..<100 where model.mic == .processing { try await Task.sleep(for: .milliseconds(50)) }
        model.textDidChange()
        if case .error(let text) = model.mic { return text }
        XCTAssertEqual(model.mic, .idle, words)
        return nil
    }

    private var kept: [DictationRecord] { history.all() }

    func testItTranslatesWhatIsWritten() async throws {
        box.before = "kal milte "
        box.after = "hain, 6 baje"
        let message = try await say("Mic drop, translate what's written here into English")
        XCTAssertNil(message)
        XCTAssertEqual(box.before + box.after, "See you tomorrow at 6.")
        XCTAssertTrue(MadeUpAnswers.question.contains("<text>\nkal milte hain, 6 baje\n</text>"), "All of the text, wherever the cursor is")
        XCTAssertNil(model.restyle, "There is no dictation the row could be for")
        XCTAssertEqual(kept.map(\.cleaned), ["See you tomorrow at 6."])
    }

    func testUndoAndRedoAreDoneWithoutAskingAnybody() async throws {
        box.before = "hey can u send me the files"
        try await say("Mic drop, make this formal")
        XCTAssertEqual(box.before, "Could you please send me the files?")
        var message = try await say("Mic drop, undo")
        XCTAssertNil(message)
        XCTAssertEqual(box.before, "hey can u send me the files")
        XCTAssertEqual(MadeUpAnswers.asked, 1, "Only what was said, not what to do about it")
        try await say("Mic drop, redo that")
        XCTAssertEqual(box.before, "Could you please send me the files?")
        try await say("Mic drop, go back to how it was") // said in other words
        XCTAssertEqual(box.before, "hey can u send me the files")
        message = try await say("Mic drop, undo")
        XCTAssertEqual(message, Strings.Message.nothingToUndo)
        XCTAssertEqual(box.before, "hey can u send me the files")
        XCTAssertEqual(kept.compactMap(\.cleaned), ["Could you please send me the files?"])
        XCTAssertEqual(kept.filter { $0.cleaned == nil }.map(\.raw), ["Mic drop, undo"], "Only the one that couldn't be done: an undo that worked isn't kept")
    }

    func testUndoTakesBackADictation() async throws {
        box.before = "Hi Ram."
        try await say("um and tell me like which place you like and ill book it")
        XCTAssertTrue(box.before.count > 20)
        try await say("Mic drop, undo")
        XCTAssertEqual(box.before, "Hi Ram.")
        XCTAssertNil(model.restyle)
    }

    func testItWritesInAnEmptyBox() async throws {
        try await say("Mic drop, write that I'm busy today")
        XCTAssertEqual(box.before, "Sorry, I'm busy today. How about tomorrow?")
        try await say("Mic drop, undo")
        XCTAssertEqual(box.before, "")
        let message = try await say("Mic drop, translate this to English")
        XCTAssertEqual(message, Strings.Message.nothingToChange)
    }

    func testWhatItCannotDoChangesNothing() async throws {
        box.before = "see you there"
        for (words, why) in [("Mic drop, send it to Ram", Strings.Message.orderCannot), ("Mic drop.", Strings.Message.orderEmpty)] {
            let message = try await say(words)
            XCTAssertEqual(message, why)
        }
        box.selectedText = "there"
        let message = try await say("Mic drop, make this formal")
        XCTAssertEqual(message, Strings.Message.deselectFirst)
        XCTAssertEqual(box.before, "see you there")
        XCTAssertEqual(Set(kept.map(\.raw)), ["Mic drop, send it to Ram", "Mic drop.", "Mic drop, make this formal"], "What was said is never lost")
        XCTAssertEqual(Set(kept.map(\.status)), [.rawOnly])
    }

    /// Mike is somebody they know. That is typed, also over selected text, and never asked about as an order.
    func testASentenceToMikeIsTyped() async throws {
        for words in ["Hey Mike, drop that please", "Mike, drop the kids at school at 8", "My drop-off is at 5"] {
            box.before = ""
            let message = try await say(words)
            XCTAssertNil(message, words)
            XCTAssertEqual(box.before, "And tell me which place you like, and I'll book it.", "As every dictation is written here")
            XCTAssertFalse(MadeUpAnswers.question.contains("You carry out one spoken order"), words)
        }
        XCTAssertEqual(Set(kept.map(\.status)), [.done])
    }

    /// An order reads the whole text. What changes nothing leaves the cursor where it was.
    func testTheCursorStaysWhereItWas() async throws {
        for (words, why) in [("Mic drop, send it to Ram", Strings.Message.orderCannot), ("Mic drop, fix it", Strings.Message.looksGood),
                             ("Mic drop, go back to how it was", Strings.Message.nothingToUndo)] {
            (box.before, box.after) = ("Hi Ram. ", "See you soon.")
            let message = try await say(words)
            XCTAssertEqual(message, why)
            XCTAssertEqual([box.before, box.after], ["Hi Ram. ", "See you soon."], words)
        }
        let message = try await say("Mic drop, say something odd")
        XCTAssertEqual(message, DictationError.emptyResponse.chipText)
        XCTAssertEqual([box.before, box.after], ["Hi Ram. ", "See you soon."], "The answer was none")
    }

    /// "Mic drop is a nice keyboard", said in the middle of a text, goes there.
    func testASentenceThatOnlyBeginsSoIsTypedAtTheCursor() async throws {
        (box.before, box.after) = ("Hi Ram. ", "See you soon.")
        try await say("Mic drop is a nice keyboard")
        XCTAssertEqual([box.before, box.after], ["Hi Ram. And tell me which place you like, and I'll book it.", "See you soon."])
    }

    /// A dictation in the middle is taken back too, in other words or plainly, and comes again.
    func testUndoInTheMiddleOfAText() async throws {
        let said = "And tell me which place you like, and I'll book it."
        (box.before, box.after) = ("Hi Ram. ", "See you soon.")
        try await say("um and tell me like which place you like and ill book it")
        XCTAssertEqual([box.before, box.after], ["Hi Ram. " + said, "See you soon."])
        var message = try await say("Mic drop, go back to how it was")
        XCTAssertNil(message)
        XCTAssertEqual([box.before, box.after], ["Hi Ram. ", "See you soon."])
        message = try await say("Mic drop, bring it again")
        XCTAssertNil(message)
        XCTAssertEqual([box.before, box.after], ["Hi Ram. " + said, "See you soon."])
        message = try await say("Mic drop, undo")
        XCTAssertNil(message)
        XCTAssertEqual([box.before, box.after], ["Hi Ram. ", "See you soon."])
    }

    /// The box of an address or a code is never read.
    func testABoxForAnAddressIsNotSent() async throws {
        box.textContentType = .fullStreetAddress
        box.before = "12 Lake Road"
        model.textDidChange()
        let message = try await say("Mic drop, translate this to English")
        XCTAssertEqual(message, Strings.Message.orderNotHere)
        XCTAssertEqual(box.before, "12 Lake Road")
        XCTAssertEqual(MadeUpAnswers.asked, 1)
    }

    // MARK: - Saved texts

    private let address = "12 Example Street\nKathmandu"

    func testItTypesASavedText() async throws {
        try saved.change { $0.save(address, name: "Home address", now: Date()) }
        box.before = "I live at"
        let message = try await say("Mic drop, enter my home address")
        XCTAssertNil(message)
        XCTAssertEqual(box.before, "I live at " + address)
        XCTAssertEqual(MadeUpAnswers.asked, 1, "Only what was said")
        XCTAssertEqual(kept, [], "The address isn't kept a second time")
        try await say("Mic drop, undo")
        XCTAssertEqual(box.before, "I live at")
    }

    /// What it is for, more than any other. The text of the box is still not sent, nor is what was saved.
    func testItTypesItInABoxForAnAddress() async throws {
        try saved.change { $0.save(address, name: "Home address", now: Date()) }
        box.textContentType = .fullStreetAddress
        box.before = "Floor 2,"
        model.textDidChange()
        try await say("Mic drop, put in the place where I live")
        XCTAssertEqual(box.before, "Floor 2, " + address)
        XCTAssertFalse(MadeUpAnswers.question.contains("Floor 2") || MadeUpAnswers.question.contains("Example Street"))
        XCTAssertTrue(MadeUpAnswers.question.contains("Home address"))
        let message = try await say("Mic drop, translate this to English")
        XCTAssertEqual(message, Strings.Message.orderNotHere)
        XCTAssertEqual(box.before, "Floor 2, " + address)
    }

    /// A star is enough: what it is, the phone finds out.
    func testAFavouriteNeedsNoName() async throws {
        try saved.change { $0.save("+977 1 555 0142", name: "", now: Date()); $0.save(address, name: "", now: Date()); $0.add("7 Garden Lane, Lalitpur 44700", now: Date()) }
        try await say("Mic drop, enter my home address")
        XCTAssertEqual(box.before, address, "One that was only copied doesn't count")
        XCTAssertEqual(MadeUpAnswers.asked, 1, "Only what was said")
        box.before = ""
        try await say("Mic drop, put in the place where I live")
        XCTAssertEqual(box.before, address)
        XCTAssertTrue(MadeUpAnswers.question.contains("\nAddress\nPhone Number\n<order>") && !MadeUpAnswers.question.contains("Example Street"))
    }

    func testTheUserPicksWhenItIsNotClear() async throws {
        try saved.change { $0.save(address, name: "", now: Date()); $0.save("7 Garden Lane, Lalitpur 44700", name: "", now: Date()) }
        box.before = "I live at"
        let message = try await say("Mic drop, enter my address")
        XCTAssertEqual(message, Strings.Message.whichOne)
        XCTAssertEqual(box.before, "I live at")
        XCTAssertEqual(model.mode, .clipboard)
        XCTAssertEqual(kept, [])
        let id = try XCTUnwrap(saved.list().clips.first { $0.text == address }).id
        model.typeClip(id)
        XCTAssertEqual(box.before, "I live at " + address)
        // From then on a tap types only the text again
        model.openClipboard()
        model.typeClip(id)
        XCTAssertEqual(box.before, "I live at " + address + address)
    }

    /// Mum's number isn't "my phone number", and the address of the office isn't "my address". Hers keeps its name.
    func testSomebodyElsesIsNotTyped() async throws {
        let number = "+977 1 555 0142", office = "Office: " + address
        try saved.change { $0.save(number, name: "Mum", now: Date()); $0.save(office, name: "", now: Date()) }
        for (order, text) in [("type my phone number", number), ("type my address", office)] {
            box.before = ""
            let message = try await say("Mic drop, " + order)
            XCTAssertEqual(message, Strings.Message.whichOne)
            XCTAssertEqual(box.before, "", order)
            XCTAssertEqual(model.mode, .clipboard)
            model.typeClip(try XCTUnwrap(saved.list().clips.first { $0.text == text }).id)
            XCTAssertEqual(box.before, text)
        }
        XCTAssertEqual(saved.list().clips.first { $0.text == number }?.name, "Mum")
        box.before = ""
        try await say("Mic drop, type Mum")
        XCTAssertEqual(box.before, number)
    }

    /// OpenAI is only told "Phone Number", and may take that for Dad's.
    func testTheirsIsNotTypedForSomebodyElses() async throws {
        try saved.change { $0.save("+977 1 555 0142", name: "", now: Date()) }
        let message = try await say("Mic drop, put in Dad's number")
        XCTAssertEqual(message, Strings.Message.whichOne)
        XCTAssertEqual(box.before, "")
        XCTAssertEqual(model.mode, .clipboard)
    }

    /// What was typed by hand before it is learned.
    func testASavedTextTeachesNothing() async throws {
        try saved.change { $0.save("Quokka Street 12, Zanzibar", name: "Home address", now: Date()) }
        for letter in "hello" { model.type(String(letter)) }
        model.space()
        try await say("Mic drop, enter my home address")
        XCTAssertEqual(box.before, "Hello Quokka Street 12, Zanzibar")
        model.space()
        model.willDisappear()
        try await Task.sleep(for: .seconds(0.5))
        XCTAssertEqual(try LearnedWordsStore.shared()?.load().count, 1)
    }

    /// It was asked about the box the order was said in.
    func testTheQuestionGoesWithItsBox() async throws {
        let odd = "Where the old mill was, third door"
        try saved.change { $0.save(odd, name: "", now: Date()) }
        try await say("Mic drop, add my home address")
        XCTAssertEqual(model.mode, .clipboard)
        box.documentIdentifier = UUID()
        box.before = "Another"
        model.textDidChange()
        XCTAssertEqual(model.mode, .letters)
        model.openClipboard()
        model.typeClip(try XCTUnwrap(saved.list().clips.first).id)
        XCTAssertEqual(box.before, "Another" + odd, "As a tap always does")
        XCTAssertNil(saved.list().clips.first?.name)
    }

    /// Nothing that is selected goes for it, also when it was selected while OpenAI was asked.
    func testItTakesThePlaceOfNothing() async throws {
        try saved.change { $0.save(address, name: "Home address", now: Date()) }
        box.before = "I live at"
        MadeUpAnswers.wait = 0.8
        try await start("Mic drop, put in the place where I live")
        for _ in 0..<100 where MadeUpAnswers.asked < 2 { try await Task.sleep(for: .milliseconds(20)) }
        box.selectedText = "live"
        for _ in 0..<100 where model.mic == .processing { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(model.mic, .error(Strings.Message.deselectFirst))
        XCTAssertEqual(box.before, "I live at")
    }

    /// It is a favourite, and nobody could know what it is: it is never said that there is none. One tap, and the next time it is known.
    func testAFavouriteThatIsNotRecognisedIsAskedForOnce() async throws {
        let odd = "Where the old mill was, third door"
        try saved.change { $0.save("Thanks!", name: "", now: Date()); $0.save(odd, name: "", now: Date()); $0.add("Order 48213", now: Date()) }
        let message = try await say("Mic drop, add my home address")
        XCTAssertEqual(message, Strings.Message.whichOne)
        XCTAssertEqual(model.mode, .clipboard)
        model.typeClip(try XCTUnwrap(saved.list().clips.first { $0.text == odd }).id)
        XCTAssertEqual(box.before, odd)
        for _ in 1...50 where saved.list().clips.first(where: { $0.text == odd })?.name == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(saved.list().clips.first { $0.text == odd }?.name, "Home address")
        for order in ["Mic drop, add my home address", "Mic drop, enter my address"] {
            box.before = ""
            try await say(order)
            XCTAssertEqual(box.before, odd, order)
        }
        // OpenAI found none either
        box.before = ""
        let other = try await say("Mic drop, type my passport number")
        XCTAssertEqual(other, Strings.Message.whichOne)
        model.typeClip(try XCTUnwrap(saved.list().clips.first { $0.text == "Order 48213" }).id)
        XCTAssertNil(saved.list().clips.first { $0.text == "Order 48213" }?.name, "One that was only copied stays so")
    }

    /// iOS finds other addresses than a Mac does.
    func testAddressesAreKnownOnTheIPhone() {
        for text in ["House No 1234, Phase 7, Mohali", "Home House number 12 street number 5 Guru Nagar near main market Ludhiana", "Home 1234 Sector 70 Mohali Punjab", "Kathmandu-10, New Baneshwor"] {
            XCTAssertEqual(SavedKind.of(text), .address, text)
        }
        for text in ["Thanks, I'll get back to you today.", "Take a left at Baker Street, then call me", "Meet me near the temple, Example Colony", "12 tickets to Delhi, 3 to Pune", "2 kg rice, 1 l milk, 3 eggs"] {
            XCTAssertNil(SavedKind.of(text), text)
        }
    }

    func testOneThatIsNotSavedIsSaidSo() async throws {
        let message = try await say("Mic drop, type my passport number")
        XCTAssertEqual(message, Strings.Message.notSaved)
        XCTAssertEqual(box.before, "")
    }

    func testASentenceThatOnlyBeginsSoIsTyped() async throws {
        try await say("Mic drop is a nice keyboard")
        XCTAssertEqual(box.before, "And tell me which place you like, and I'll book it.", "As every dictation is written here")
        XCTAssertEqual(kept.map(\.status), [.done])
        XCTAssertEqual(model.restyle?.raw, "Mic drop is a nice keyboard")
    }

    /// Typed on while OpenAI was at it: what is there now stays.
    func testTextThatChangedMeanwhileIsLeftAlone() async throws {
        box.before = "kal milte hain, 6 baje"
        MadeUpAnswers.wait = 0.8
        try await start("Mic drop, translate this into English")
        for _ in 0..<100 where MadeUpAnswers.asked < 2 { try await Task.sleep(for: .milliseconds(20)) }
        model.type("!")
        for _ in 0..<100 where model.mic == .processing { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(box.before, "kal milte hain, 6 baje!")
        XCTAssertEqual(model.mic, .error(Strings.Message.changedCannotReplace))
    }

    func testTheCrossStopsIt() async throws {
        box.before = "kal milte hain, 6 baje"
        MadeUpAnswers.wait = 0.8
        try await start("Mic drop, translate this into English")
        for _ in 0..<100 where MadeUpAnswers.asked < 2 { try await Task.sleep(for: .milliseconds(20)) }
        model.cancelDictation()
        try await Task.sleep(for: .seconds(1.2))
        XCTAssertEqual(box.before, "kal milte hain, 6 baje")
        XCTAssertEqual(model.mic, .idle)
        XCTAssertEqual(kept, [])
    }

    /// Never in the wrong place: another chat was opened meanwhile.
    func testAnotherBoxIsLeftAlone() async throws {
        box.before = "kal milte hain, 6 baje"
        MadeUpAnswers.wait = 0.8
        try await start("Mic drop, translate this into English")
        for _ in 0..<100 where MadeUpAnswers.asked < 2 { try await Task.sleep(for: .milliseconds(20)) }
        box.documentIdentifier = UUID()
        for _ in 0..<100 where model.mic == .processing { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(box.before, "kal milte hain, 6 baje")
        XCTAssertEqual(kept.map(\.raw), ["Mic drop, translate this into English"], "Its words are in History")
    }
}
