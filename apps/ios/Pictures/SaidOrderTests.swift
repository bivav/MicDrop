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
        model = KeyboardModel(recorder: recorder, history: history)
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

    private func start(_ words: String, isHeld: Bool = false) async throws {
        for _ in 0..<50 where model.mic != .idle { try await Task.sleep(for: .milliseconds(100)) }
        TryOut.says = words
        MadeUpAnswers.asked = 0
        MadeUpAnswers.question = ""
        isHeld ? model.longPressMic() : model.tapMic()
        func records() -> Bool { if case .recording = model.mic { true } else { false } }
        for _ in 0..<400 where !records() { try await Task.sleep(for: .milliseconds(50)) } // a busy Mac takes long to open WebKit
        XCTAssertTrue(records(), "It doesn't record: \(words)")
        try await Task.sleep(for: .seconds(0.9))
        model.tapMic()
    }

    /// What the strip says at the end, if anything.
    @discardableResult private func say(_ words: String) async throws -> String? {
        try await start(words)
        for _ in 0..<200 where model.mic == .processing { try await Task.sleep(for: .milliseconds(50)) }
        model.textDidChange()
        if case .error(let text) = model.mic { return text }
        XCTAssertEqual(model.mic, .idle, words)
        return nil
    }

    private var kept: [DictationRecord] { history.all() }
    /// What a dictation becomes here, whatever was said.
    private static let written = "And tell me which place you like, and I'll book it."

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
        XCTAssertEqual(box.before, "see you there")
        XCTAssertEqual(Set(kept.map(\.raw)), ["Mic drop, send it to Ram"], "What was said is never lost. \"Mic drop\" alone says nothing")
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

    func testOnlyTheSelectedTextIsChanged() async throws {
        box.before = "Hi Ram. "
        box.selectedText = "kal milte hain, 6 baje"
        box.after = " Bye"
        let message = try await say("Mic drop, translate this into English")
        XCTAssertNil(message)
        XCTAssertTrue(MadeUpAnswers.question.contains("<text>\nkal milte hain, 6 baje\n</text>"))
        XCTAssertEqual(box.before + box.after, "Hi Ram. See you tomorrow at 6. Bye")
        try await say("Mic drop, undo")
        XCTAssertEqual(box.before + box.after, "Hi Ram. kal milte hain, 6 baje Bye")
    }

    /// Of a long selection iOS tells a keyboard only the first and the last sentence. All of it is read, and only it is changed.
    func testAllOfALongSelectionIsChanged() async throws {
        let picked = "kal milte hain. Phir hum bazaar jaayenge. Aur 6 baje ghar."
        box.cutsSelection = true
        box.before = "Hi Ram. "
        box.selectedText = picked
        box.after = " Bye"
        XCTAssertEqual(box.selectedText, "kal milte hain.   Aur 6 baje ghar.")
        let message = try await say("Mic drop, translate this into English")
        XCTAssertNil(message)
        XCTAssertTrue(MadeUpAnswers.question.contains("<text>\n\(picked)\n</text>"))
        XCTAssertEqual(box.before + box.after, "Hi Ram. Call me tomorrow, okay? Bye")
        try await say("Mic drop, undo")
        XCTAssertEqual(box.before + box.after, "Hi Ram. \(picked) Bye")
    }

    /// Many apps show a keyboard only the line with the cursor, or a few letters of it.
    func testAllOfALongTextIsRead() async throws {
        let text = (1...90).map { "This is line number \($0) of a long text, which goes on." }.joined(separator: "\n")
        XCTAssertGreaterThan(text.count, 2 * MessageToFix.maxLength)
        box.before = String(text.prefix(2500))
        box.after = String(text.dropFirst(2500))
        box.showsOneLine = true
        box.showsAtMost = 40
        let message = try await say("Mic drop, delete everything")
        XCTAssertNil(message)
        XCTAssertTrue(MadeUpAnswers.question.contains("<text>\n\(text)\n</text>"))
        XCTAssertEqual(box.before + box.after, "")
        try await say("Mic drop, undo")
        XCTAssertEqual(box.before + box.after, text)
    }

    /// What was said before "mic drop" belongs to the text, at the cursor.
    func testAnOrderInTheMiddleOfTalking() async throws {
        box.before = "kal milte hain,"
        box.after = " Bye"
        let message = try await say("6 baje. Mic drop, translate this into English")
        XCTAssertNil(message)
        XCTAssertTrue(MadeUpAnswers.question.contains("<said_before>"))
        XCTAssertTrue(MadeUpAnswers.question.contains("<text>\nkal milte hain, "), MadeUpAnswers.question)
        XCTAssertTrue(MadeUpAnswers.question.contains(" Bye\n</text>"))
        XCTAssertEqual(box.before + box.after, "Call me tomorrow, okay?")
        try await say("Mic drop, undo")
        XCTAssertEqual(box.before + box.after, "kal milte hain, Bye")
    }

    /// The words aren't lost when the order can't be done, and the cursor is where it was.
    func testWhatWasSaidBeforeAnOrderThatFailsIsTyped() async throws {
        box.before = "Hi Ram."
        box.after = " Bye"
        let message = try await say("I'll be late. Mic drop, send it")
        XCTAssertEqual(message, Strings.Message.orderCannot)
        XCTAssertTrue(box.before.hasPrefix("Hi Ram. ") && box.before.count > 12, box.before)
        XCTAssertEqual(box.after, " Bye")
        XCTAssertEqual(kept.count, 1)
    }

    /// OpenAI can't be asked: the words are in the box, and the whole sentence in History, where it can be tried again.
    func testWhatWasSaidBeforeAnOrderThatCannotBeAskedIsTyped() async throws {
        box.before = "Hi Ram."
        MadeUpAnswers.wait = 0.6
        try await start("I'll be late. Mic drop, make it polite")
        for _ in 0..<200 where MadeUpAnswers.asked < 2 { try await Task.sleep(for: .milliseconds(20)) } // heard, and now the words before it
        MadeUpAnswers.isOffline = true
        for _ in 0..<200 where model.mic == .processing { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(model.mic, .error(Strings.Message.offline))
        XCTAssertTrue(["Hi Ram. \(Self.written)", "Hi Ram. I'll be late"].contains(box.before), box.before)
        XCTAssertEqual(kept.map(\.status), [.rawOnly])
    }

    /// Held, they are written exactly as they were said, also when another style is chosen.
    func testWordsBeforeAnOrderAreRawWhenTheMicWasHeld() async throws {
        box.before = "Hi Ram."
        try await start("i'll be late. Mic drop, send it", isHeld: true)
        for _ in 0..<200 where model.mic == .processing { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(box.before, "Hi Ram. i'll be late")
    }

    /// Redo comes first: after new words there is nothing to do again. Both are in the box then, and the words in History.
    func testWordsBeforeARedoAreTypedAfterIt() async throws {
        for redo in ["redo", "bring it again"] { // known here, and said in other words
            box.before = "hey can u send me the files"
            for order in ["make this formal", "undo"] {
                let message = try await say("Mic drop, \(order)")
                XCTAssertNil(message, order)
            }
            let message = try await say("See you at the station at nine. Mic drop, \(redo)")
            XCTAssertNil(message)
            XCTAssertEqual(box.before, "Could you please send me the files? \(Self.written)")
            XCTAssertEqual(kept.first { $0.raw?.hasPrefix("See you") == true }?.cleaned, Self.written)
            try history.clear()
        }
        let message = try await say("See you at the station at nine. Mic drop, redo")
        XCTAssertEqual(message, Strings.Message.nothingToRedo)
        XCTAssertTrue(box.before.hasSuffix("\(Self.written) \(Self.written)"), box.before)
    }

    /// What they take back before it is in the box is still in History, as every dictation that was undone.
    func testWordsThatAnOrderTakesBackStayInHistory() async throws {
        box.before = "Hi Ram."
        for order in ["undo", "go back to how it was"] {
            let message = try await say("See you at nine. Mic drop, \(order)")
            XCTAssertNil(message)
            XCTAssertEqual(box.before, "Hi Ram.")
        }
        try await say("See you at ten. Mic drop, delete everything")
        XCTAssertEqual(box.before, "")
        XCTAssertEqual(Set(kept.map(\.raw)), ["See you at nine. Mic drop, undo", "See you at nine. Mic drop, go back to how it was", "See you at ten. Mic drop, delete everything"])
    }

    /// The whole sentence is typed, and the next one is no order.
    func testASentenceThatEndsWithMicDropIsTyped() async throws {
        for words in ["My friend made Mic Drop.", "He won the debate, mic drop."] {
            box.before = ""
            let message = try await say(words)
            XCTAssertNil(message)
            XCTAssertEqual(box.before, Self.written)
            XCTAssertEqual(MadeUpAnswers.question, MadeUpAnswers.question.replacingOccurrences(of: "You carry out one spoken order", with: ""))
            try await say("write to me when you are home")
            XCTAssertEqual(box.before, "\(Self.written) \(Self.written)")
            XCTAssertEqual(kept.first?.raw, "write to me when you are home")
        }
    }

    func testAQuestionIsAnsweredOnTheClipboard() async throws {
        var copied: [String] = []
        model.copies = { copied.append($0) }
        box.before = "kal "
        box.after = "aayenge"
        let message = try await say("Mic drop, what does this mean?")
        XCTAssertEqual(message, Strings.Message.orderAnswered)
        XCTAssertEqual(copied, ["It means that they will come."])
        XCTAssertEqual([box.before, box.after], ["kal ", "aayenge"], "The cursor too")
        XCTAssertEqual(kept.map(\.cleaned), copied)
    }

    func testSomethingNewGoesBelowWhatIsThere() async throws {
        box.before = "Hi Ram, see you at 6.\n"
        try await say("Mic drop, a birthday wish for my sister")
        XCTAssertEqual(box.before, "Hi Ram, see you at 6.\n\nHappy birthday, sis!")
    }

    /// "Mic drop", a pause that ends the dictation, and then what to do.
    func testAfterMicDropAloneTheNextWordsAreTheOrder() async throws {
        box.before = "hey can u send me the files"
        let message = try await say("Mic drop.")
        XCTAssertEqual(message, Strings.Message.orderEmpty)
        for _ in 0..<80 where model.mic != .idle { try await Task.sleep(for: .milliseconds(100)) }
        try await say("Make this formal")
        XCTAssertEqual(box.before, "Could you please send me the files?")
        try await say("Make this formal")
        XCTAssertTrue(box.before.hasPrefix("Could you please send me the files? "), "Only once: this is a dictation")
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
        for _ in 0..<200 where model.mic == .processing { try await Task.sleep(for: .milliseconds(50)) }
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
        for _ in 0..<200 where model.mic == .processing { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(box.before, "kal milte hain, 6 baje")
        XCTAssertEqual(kept.map(\.raw), ["Mic drop, translate this into English"], "Its words are in History")
    }
}
