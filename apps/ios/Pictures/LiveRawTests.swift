import DictationCore
import UIKit
import XCTest

/// Raw is typed while it is said, with a pretend box and a line that says what the test wants. The line itself: `LiveLineTests`.
@MainActor
final class LiveRawTests: XCTestCase {
    private final class PretendLine: LiveLine, @unchecked Sendable {
        @MainActor var onText: (@MainActor (String) -> Void)?
        var end: (text: String, isWhole: Bool) = ("", false)
        func open() {}
        func add(_ sound: Data) {}
        func finish() async -> (text: String, isWhole: Bool) { end }
        func close() {}
    }

    private var line: PretendLine!
    private var box: PretendBox!
    private var host: PretendHost!
    private var model: KeyboardModel!
    private var live: LiveTyping!

    override func setUp() async throws {
        line = PretendLine()
        box = PretendBox()
        host = PretendHost(box)
        model = KeyboardModel(recorder: WebAudioRecorder(hostView: UIView()), history: nil)
        model.host = host
        model.setStyle(.polish)
        model.willAppear()
        model.mic = .idle
        live = LiveTyping(line: line, field: box.documentIdentifier, box: { [box] in box })
    }

    override func tearDown() async throws {
        model.setStyle(.polish)
        model.willDisappear()
    }

    private func say(_ pieces: String...) -> [String] {
        var all = ""
        return pieces.map { all += $0; line.onText?(all); return box.before }
    }

    func testWordsGoInWhileTheyAreSaid() {
        box.before = "Hi Ram."
        XCTAssertEqual(say("um ", "so ", "let's"), ["Hi Ram.", "Hi Ram. um so", "Hi Ram. um so let's"], "After um, it could still be an order")
        XCTAssertEqual(live.typed, " um so let's")
    }

    /// In English letters, like everything that is typed. How a word is written is only clear when all of it was said.
    func testHindiAndNepaliAreTypedInEnglishLettersWordByWord() {
        XCTAssertEqual(say("क", "ल ", "meet", "ing है", " ना"), ["", "kal", "kal meet", "kal meeting", "kal meeting hai"])
        box.before = ""
        live = LiveTyping(line: line, field: box.documentIdentifier, box: { [box] in box })
        XCTAssertEqual(say("मलाई ", "भोलि ", "phone ", "गर ", "है "), ["malai", "malai bholi", "malai bholi phone", "malai bholi phone gara", "malai bholi phone gara hai"])
    }

    /// Which of the two it is can become clear later: no word comes twice, and the end puts the first ones right.
    func testTheEndPutsTheFirstWordsRightInNepali() async {
        XCTAssertEqual(say("आज ", "घर ", "जान ", "मन ", "छैन ").last, "aaj ghar jaan man chaina")
        let whole = LanguageCommand.parse("आज घर जान मन छैन।").asSaid
        let inserted = await model.settle(live, as: whole)
        XCTAssertEqual(inserted, whole)
        XCTAssertEqual(box.before, "aaja ghar jana man chaina")
    }

    /// The final words can differ from the first ones, even early on.
    func testTheFinalWordsTakeThePlaceOfTheFirstOnes() async {
        box.before = "Hi Ram."
        _ = say("um ", "so ", "let's ", "meet ")
        line.end = ("Um, so let's meet on Tuesday, no, Wednesday at six", true)
        let heard = await live.finish()
        let inserted = await model.settle(live, as: LanguageCommand.parse(heard ?? "").asSaid)
        XCTAssertEqual(inserted, " Um so let's meet on Tuesday no Wednesday at six")
        XCTAssertEqual(box.before, "Hi Ram. Um so let's meet on Tuesday no Wednesday at six")
    }

    /// A full stop waits until more is said: it is a gap then, or nothing at the end of a short message.
    func testAGapGoesInWithTheWordsAfterIt() async {
        XCTAssertEqual(say("Huncha.", " Bholi", " kura garamla."), ["Huncha", "Huncha.. Bholi", "Huncha.. Bholi kura garamla"])
        _ = await model.settle(live, as: LanguageCommand.parse("Huncha. Bholi kura garamla.").asSaid)
        XCTAssertEqual(box.before, "Huncha.. Bholi kura garamla..")
    }

    /// Its first words wait until it is clear that they are none.
    func testAnOrderIsNotTyped() {
        XCTAssertEqual(say("Mic ", "drop, ", "translate ", "this "), ["", "", "", ""])
        live = LiveTyping(line: line, field: box.documentIdentifier, box: { [box] in box })
        XCTAssertEqual(say("Make ", "it ", "short "), ["", "Make it", "Make it short"])
    }

    /// Said after other words, those are typed and it isn't.
    func testWordsAreTypedUpToAnOrder() async {
        XCTAssertEqual(say("so ", "see you. ", "Mic ", "drop, ", "make "), ["so", "so see you", "so see you", "so see you", "so see you"])
        let inserted = await model.settle(live, as: "")
        XCTAssertEqual(inserted, "")
        XCTAssertEqual(box.before, "", "An order after all, from its first word")
    }

    func testNothingIsTypedInAnotherBoxOrOverASelection() {
        _ = say("um ", "so ")
        box.documentIdentifier = UUID()
        line.onText?("um so let's")
        XCTAssertEqual(box.before, "um so")
    }

    func testTheEndIsPutRight() async {
        // All of it was heard, the last words after the tap
        _ = say("um ", "so ")
        let inserted = await model.settle(live, as: "um so let's meet")
        XCTAssertEqual(box.before, "um so let's meet")
        XCTAssertEqual(inserted, "um so let's meet")
    }

    func testTheRecordingReplacesTheWordsOfABrokenLine() async {
        box.before = "Hi Ram."
        _ = say("um ", "sew ")
        line.end = ("um sew", false)
        let heard = await live.finish()
        XCTAssertNil(heard)
        let inserted = await model.settle(live, as: "um so let's meet")
        XCTAssertEqual(box.before, "Hi Ram. um so let's meet")
        XCTAssertEqual(inserted, " um so let's meet")
    }

    /// iOS paused the sound for a moment. The line heard all it got, but not all that was said: the recording has it.
    func testTheRecordingIsUsedWhenSoundWasMissing() async {
        _ = say("um ", "meet")
        line.end = ("um meet", true)
        live.missed()
        let heard = await live.finish()
        XCTAssertNil(heard)
    }

    /// ✕ while the last words are put right: whenever it comes, nothing of the dictation stays.
    func testACancelledEndTakesEverythingBack() async {
        for wait in [0, 15, 45, 80, 150] {
            box.before = "Hi Ram."
            live = LiveTyping(line: line, field: box.documentIdentifier, box: { [box] in box })
            _ = say("um ", "sew ")
            model.live = live
            model.mic = .processing
            let end = Task { await model.settle(live, as: "um so let's meet") }
            try? await Task.sleep(for: .milliseconds(wait))
            model.cancelDictation()
            _ = await end.value
            for _ in 0..<100 where box.before != "Hi Ram." { try? await Task.sleep(for: .milliseconds(10)) }
            XCTAssertEqual(box.before, "Hi Ram.", "After \(wait) ms")
            try? await Task.sleep(for: .milliseconds(200))
            XCTAssertEqual(box.before, "Hi Ram.", "After \(wait) ms, a moment later")
        }
    }

    /// The star steps the cursor through the text to read it: a word would land in the middle.
    func testNothingIsTypedWhileTheMessageIsRead() async throws {
        try XCTSkipUnless(TryOut.isOn, "With a key, OpenAI would be asked")
        box.before = "one line\nanother line\nand the last one"
        box.showsOneLine = true
        model.textDidChange()
        model.openStyles()
        model.choose(.polish)
        try? await Task.sleep(for: .milliseconds(60))
        XCTAssertNil(model.liveBox(model.session))
        for _ in 0..<300 where model.restyle?.isWorking == true { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(model.liveBox(model.session))
    }

    func testWhatWasTypedBetweenIsLeftAlone() async {
        _ = say("um ", "so ")
        box.before += "x"
        let inserted = await model.settle(live, as: "um so let's meet")
        XCTAssertNil(inserted)
        XCTAssertEqual(box.before, "um sox")
    }

    /// Raw, chosen after a dictation or on the pill, is also how the next one is typed.
    func testRawStaysOnForTheNextDictation() async {
        box.before = "Send it"
        model.setStyle(.polish)
        model.offerRestyle(inserted: "Send it", raw: "um send it", as: .polish)
        model.choose(.raw)
        XCTAssertEqual(model.style, .raw)
        for _ in 0..<100 where model.restyle?.isWorking == true { try? await Task.sleep(for: .milliseconds(10)) }
        model.choose(.polish)
        XCTAssertEqual(model.style, .polish)

        model.nextStyle()
        XCTAssertEqual(model.style, .raw)
        model.setStyle(.polish)
    }

    /// Off, no line is opened, and the recorder doesn't hand out the sound: the recording is sent at the end, as for the others.
    func testNothingIsSentWhileItIsSaidUnlessItIsTurnedOn() {
        let defaults = UserDefaults.appGroup ?? .standard, before = AppSettings.load(from: defaults)
        defer { before.save(to: defaults) }
        var settings = before
        settings.writesIn = nil // a chosen language needs the whole recording
        settings.typesRawLive = false
        settings.save(to: defaults)
        XCTAssertNil(model.newLive(raw: true, in: model.session))
        settings.typesRawLive = true
        settings.save(to: defaults)
        XCTAssertNotNil(model.newLive(raw: true, in: model.session))
        XCTAssertNil(model.newLive(raw: false, in: model.session))
    }

    /// While a dictation starts, the pill waits: one in Raw would stay Raw, but the pill would say Balanced.
    func testThePillWaitsWhileADictationStarts() {
        model.stage("voice-starting", .init(suggestions: [], error: "", emojiSearch: "", emojiSearchEmpty: "", voiceSeconds: 0,
                                            clipboardFavourites: [], clipboardRecent: [], clipboardEdit: ""))
        XCTAssertTrue(model.isStarting)
        model.setStyle(.raw)
        model.nextStyle()
        XCTAssertEqual(model.style, .raw)
    }
}
