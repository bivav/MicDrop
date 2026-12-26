import DictationCore
import UIKit
import XCTest

/// The row after a dictation, or for typed text: ✕, Raw, Shorten and Polish, with a pretend text box and made-up
/// answers (`TryOut`). What is asked and which answers are taken: `RewriteTests`.
@MainActor
final class StyleRowTests: XCTestCase {
    private let said = "um so can you maybe send me the files from yesterday", written = "Can you send me the files from yesterday?"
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

    /// As after a dictation.
    private func dictate(after earlier: String = "", as style: KeyboardModel.Way = .polish) {
        model.setStyle(style)
        box.before = earlier
        let inserted = TypingRules.textToInsert(dictated: style == .raw ? said : style == .shorter ? "Send yesterday's files?" : written, before: earlier)
        box.insertText(inserted)
        model.offerRestyle(inserted: inserted, raw: said, as: style)
        model.textDidChange()
    }

    private func finish() async {
        for _ in 0..<300 where model.restyle?.isWorking == true { try? await Task.sleep(for: .milliseconds(10)) }
        model.textDidChange()
    }

    /// Chosen when it already is, Shorten and Polish go one step further.
    private func choose(_ way: KeyboardModel.Way) async {
        model.choose(way)
        await finish()
    }

    /// The row says how the dictation was written, and a tap on that goes on from there.
    func testTheRowShowsHowItWasWrittenAndATapGoesFurther() async {
        for style in KeyboardModel.Way.allCases {
            dictate(as: style)
            XCTAssertEqual(model.restyle?.way, style)
        }
        dictate()
        await choose(.polish)
        XCTAssertNotEqual(box.before, written)
        XCTAssertEqual(model.restyle?.versions[.polish], [written, box.before], "Polish²")
    }

    func testAnOptionWritesItsFirstVersionAndOneMoreTapTheNext() async {
        dictate()
        var last = written
        await choose(.shorter)
        for number in 1...2 {
            XCTAssertLessThan(box.before.count, last.count)
            XCTAssertEqual(model.restyle?.way, .shorter)
            XCTAssertEqual(model.restyle?.versions[.shorter]?.count, number)
            last = box.before
            if number == 1 { await choose(.shorter) }
        }
    }

    func testComingBackToAnOptionShowsItsLastVersionWithoutAskingAgain() async {
        dictate(after: "Hi Ram.")
        await choose(.shorter)
        await choose(.shorter)
        let short = box.before
        await choose(.polish)
        XCTAssertEqual(box.before, "Hi Ram. " + written)
        await choose(.polish)
        let polished = box.before
        XCTAssertTrue(polished.contains("from yesterday"), "Polish goes on from its own version, not from the short one: \(polished)")
        let asked = MadeUpAnswers.asked
        await choose(.shorter)
        XCTAssertEqual(box.before, short)
        await choose(.polish)
        XCTAssertEqual(box.before, polished)
        await choose(.raw)
        XCTAssertEqual(box.before, "Hi Ram. " + said)
        await choose(.shorter)
        XCTAssertEqual(box.before, short)
        XCTAssertEqual(model.restyle?.versions[.shorter]?.count, 2)
        XCTAssertEqual(MadeUpAnswers.asked, asked)
    }

    func testRawHasNoNextStep() async {
        dictate(after: "Hi Ram.")
        await choose(.raw)
        let text = box.before, asked = MadeUpAnswers.asked
        await choose(.raw)
        XCTAssertEqual(box.before, text)
        XCTAssertEqual(model.restyle?.way, .raw)
        XCTAssertEqual(MadeUpAnswers.asked, asked)
    }

    /// Two quick taps are one: they don't go two steps.
    func testADoubleTapOnAnOptionGoesOneStep() async {
        dictate()
        model.tapOption(.shorter)
        await finish()
        model.tapOption(.shorter)
        await finish()
        XCTAssertEqual(model.restyle?.versions[.shorter]?.count, 1)
        model.tapOption(.raw) // another one is not a double tap
        await finish()
        XCTAssertEqual(model.restyle?.way, .raw)
        model.tapOption(.shorter)
        await finish()
        try? await Task.sleep(for: .seconds(Design.Time.doubleTapMic + 0.05))
        model.tapOption(.shorter)
        await finish()
        XCTAssertEqual(model.restyle?.versions[.shorter]?.count, 2)
    }

    func testPolishAfterAShortDictationStartsFromWhatWasSaid() async {
        dictate(as: .shorter)
        await choose(.polish)
        XCTAssertTrue(box.before.contains("from yesterday"), box.before)
        await choose(.shorter)
        XCTAssertEqual(box.before, "Send yesterday's files?")
    }

    /// "10:30, no wait, 11:15": the time that was taken back can go. One that was written can't.
    func testATimeThatWasTakenBackCanGo() async {
        let corrected = "ok so the meeting is at 10:30, no wait, 11:15 on friday"
        for (way, first, second) in [(KeyboardModel.Way.polish, "The meeting is at 11:15 on Friday.", "Our meeting is on Friday at 11:15."),
                                     (.shorter, "Meeting's at 11:15 on Friday.", "Meeting's at 11:15 on Friday.")] { // the next one would lose it
            box.before = corrected
            model.setStyle(.raw)
            model.offerRestyle(inserted: corrected, raw: corrected, as: .raw)
            await choose(way)
            XCTAssertEqual(box.before, first)
            await choose(way)
            XCTAssertEqual(box.before, second)
            model.mic = .idle // "Couldn't be rewritten" would be there for a moment
            await choose(.raw)
            XCTAssertEqual(box.before, corrected)
        }
        // After Shorten, Polish starts from what was said too
        box.before = "Meeting's at 11:15 on Friday."
        model.offerRestyle(inserted: box.before, raw: corrected, as: .shorter)
        await choose(.polish)
        XCTAssertEqual(box.before, "The meeting is at 11:15 on Friday.")
    }

    /// "… in Nepali" was said: the other option is in those letters as well.
    func testTheLettersThatWereAskedForStay() async {
        box.before = "भोलि phone गर"
        model.offerRestyle(inserted: box.before, raw: "malai bholi phone gara hai", script: .nepali, as: .shorter)
        await choose(.polish)
        XCTAssertEqual(box.before, "मलाई भोलि phone गर है।")
        await choose(.shorter)
        XCTAssertEqual(box.before, "भोलि phone गर")
        await choose(.raw)
        XCTAssertEqual(box.before, "malai bholi phone gara hai")
    }

    /// Close the row, and the pill says what was chosen in it: one of the same three.
    func testThePillShowsWhatWasChosenInTheRow() async {
        for way in [KeyboardModel.Way.shorter, .raw, .polish] {
            dictate(as: way == .polish ? .raw : .polish)
            await choose(way)
            model.closeStyles()
            XCTAssertEqual(model.style, way)
            XCTAssertEqual(AppSettings.load(from: UserDefaults.appGroup ?? .standard).style, way)
        }
        var seen: [String] = []
        for _ in 0..<4 { seen.append(model.style.title); model.nextStyle() }
        XCTAssertEqual(seen, ["Polish", "Raw", "Shorten", "Polish"])
    }

    func testNothingFurtherLeavesTheOptionAsItWas() async {
        dictate()
        await choose(.shorter)
        for _ in 0..<5 { await choose(.shorter) }
        let text = box.before, count = model.restyle?.versions[.shorter]?.count
        await choose(.shorter)
        XCTAssertEqual(box.before, text)
        XCTAssertEqual(model.restyle?.versions[.shorter]?.count, count)
        XCTAssertEqual(model.restyle?.way, .shorter)
    }

    func testTheOptionsStayOnWhenTheAppStillSaysTheBoxIsEmpty() async {
        box.sticksWhenEmptied = true
        dictate()
        await choose(.shorter)
        let once = box.before
        XCTAssertTrue(model.canProofread)
        XCTAssertEqual(model.shift, .off)
        await choose(.shorter)
        XCTAssertNotEqual(box.before, once)
        await choose(.raw)
        XCTAssertEqual(box.before, said)
        XCTAssertTrue(model.canProofread)
    }

    func testRawBringsBackWhatWasSaid() async {
        dictate(after: "Hi Ram.")
        await choose(.raw)
        XCTAssertEqual(box.before, "Hi Ram. " + said)
        await choose(.shorter)
        await choose(.shorter)
        XCTAssertNotEqual(box.before, "Hi Ram. " + said)
        await choose(.raw)
        XCTAssertEqual(box.before, "Hi Ram. " + said)
    }

    func testTheCrossClosesTheRowAndLeavesTheText() async {
        dictate()
        await choose(.shorter)
        let text = box.before
        model.closeStyles()
        XCTAssertNil(model.restyle)
        XCTAssertEqual(box.before, text)
    }

    func testTheCrossStopsWhatIsBeingWritten() async {
        for moment in [20, 450] { // while it reads the message, and while it waits for the answer
            dictate()
            MadeUpAnswers.wait = 0.6
            model.choose(.shorter)
            try? await Task.sleep(for: .milliseconds(moment))
            model.closeStyles()
            XCTAssertNil(model.restyle)
            try? await Task.sleep(for: .milliseconds(900))
            XCTAssertEqual(box.before, written)
        }
    }

    func testTypingOrAnotherTextClosesTheRow() async {
        dictate()
        await choose(.shorter)
        box.before += "x"
        try? await Task.sleep(for: .seconds(1)) // past the moment a slow app may need
        model.textDidChange()
        XCTAssertNil(model.restyle)
    }

    // MARK: - Typed by hand

    private func type(_ text: String) {
        box.before = ""
        model.textDidChange()
        for key in text { if key == " " { model.space() } else { model.type(String(key)) } }
        model.textDidChange()
    }

    /// Opened, and nothing else.
    private func openForTypedText() -> String {
        type("can you send me the files from yesterday?")
        let typed = box.before, asked = MadeUpAnswers.asked, moves = box.moves
        model.openStyles()
        XCTAssertNotNil(model.restyle)
        XCTAssertNil(model.restyle?.way)
        XCTAssertEqual(model.restyle?.isWorking, false)
        XCTAssertEqual(box.before, typed)
        XCTAssertEqual(box.moves, moves)
        XCTAssertEqual(MadeUpAnswers.asked, asked)
        return typed
    }

    func testTheStarOpensTheRowForTypedText() async {
        let typed = openForTypedText()
        XCTAssertEqual(typed, "Can you send me the files from yesterday?")
        await choose(.shorter)
        let once = box.before
        XCTAssertLessThan(once.count, typed.count)
        await choose(.shorter)
        let twice = box.before
        XCTAssertLessThan(twice.count, once.count)
        await choose(.polish)
        XCTAssertTrue(box.before.contains("from yesterday"), "Polish starts from what was typed: \(box.before)")
        let asked = MadeUpAnswers.asked
        await choose(.shorter)
        XCTAssertEqual(box.before, twice)
        await choose(.raw)
        XCTAssertEqual(box.before, typed)
        XCTAssertEqual(MadeUpAnswers.asked, asked)
    }

    func testPolishFixesTypedTextAndRawBringsItBack() async {
        type("i dont know")
        let typed = box.before
        model.openStyles()
        await choose(.polish)
        XCTAssertEqual(box.before, "I don't know.")
        XCTAssertEqual(model.restyle?.way, .polish)
        await choose(.raw)
        XCTAssertEqual(box.before, typed)
    }

    /// Opening the row for typed text chooses nothing. What is chosen there shows on the pill too.
    func testThePillAlsoFollowsTheRowForTypedText() async {
        _ = openForTypedText()
        model.closeStyles()
        XCTAssertEqual(model.style, .polish)
        _ = openForTypedText()
        await choose(.shorter)
        model.closeStyles()
        XCTAssertEqual(model.style, .shorter)
        _ = openForTypedText()
        await choose(.raw)
        XCTAssertEqual(model.restyle?.way, .raw)
        XCTAssertEqual(model.style, .raw)
    }

    /// Nothing to make better: it says so, and Polish is chosen.
    func testAGoodTextIsPolishedAlready() async {
        type("ok.")
        model.openStyles()
        await choose(.polish)
        XCTAssertEqual(box.before, "Ok.")
        XCTAssertEqual(model.restyle?.way, .polish)
        XCTAssertEqual(model.restyle?.versions[.polish], ["Ok."])
        XCTAssertEqual(model.mic, .error(Strings.Message.looksGood))
    }

    func testTheRowForTypedTextCloses() async {
        var typed = openForTypedText()
        model.closeStyles()
        XCTAssertNil(model.restyle)
        XCTAssertEqual(box.before, typed)

        typed = openForTypedText()
        model.type("x")
        XCTAssertNil(model.restyle)
        XCTAssertEqual(box.before, typed + "x")

        _ = openForTypedText()
        box.before = "" // sent
        try? await Task.sleep(for: .seconds(0.6)) // past the moment a slow app may need
        model.textDidChange()
        XCTAssertNil(model.restyle)
    }

    func testTheRowStaysWhenTheAppShowsTheTextALittleLater() {
        _ = openForTypedText()
        box.before = String(box.before.suffix(20))
        model.textDidChange()
        XCTAssertNotNil(model.restyle)
    }

    /// A double tap on the star opens the row, and the second tap doesn't already ask for something.
    func testASecondTapWhileTheRowOpensDoesNothing() async {
        let typed = openForTypedText(), asked = MadeUpAnswers.asked
        model.tapOption(.polish)
        await finish()
        XCTAssertNil(model.restyle?.way)
        XCTAssertEqual(box.before, typed)
        XCTAssertEqual(MadeUpAnswers.asked, asked)
        try? await Task.sleep(for: .seconds(Design.Time.doubleTapMic + 0.05))
        model.tapOption(.shorter)
        await finish()
        XCTAssertEqual(model.restyle?.way, .shorter)
    }

    func testThereIsNoRowForNothing() {
        type("")
        model.openStyles()
        XCTAssertNil(model.restyle)
    }
}
