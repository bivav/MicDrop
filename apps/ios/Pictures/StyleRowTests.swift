import DictationCore
import UIKit
import XCTest

/// The row after a dictation, or for typed text: ✕, Raw, Balanced and Polish, with a pretend text box and made-up
/// answers (`TryOut`). What is asked and which answers are taken: `RewriteTests`.
@MainActor
final class StyleRowTests: XCTestCase {
    private let said = "um so can you maybe send me the files from yesterday", written = "Can you send me the files from yesterday?"
    private let balanced = "Can you maybe send me the files from yesterday?"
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
        model.setStyle(.polish)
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
        let inserted = TypingRules.textToInsert(dictated: style == .raw ? said : style == .balanced ? balanced : written, before: earlier)
        box.insertText(inserted)
        model.offerRestyle(inserted: inserted, raw: said, as: style)
        model.textDidChange()
    }

    private func finish() async {
        for _ in 0..<300 where model.restyle?.isWorking == true { try? await Task.sleep(for: .milliseconds(10)) }
        model.textDidChange()
    }

    /// Chosen when it already is, Polish goes one step further.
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
        dictate(as: .raw)
        for (number, text) in [written, "Could you send me the files from yesterday?"].enumerated() {
            await choose(.polish)
            XCTAssertEqual(box.before, text)
            XCTAssertEqual(model.restyle?.way, .polish)
            XCTAssertEqual(model.restyle?.versions[.polish]?.count, number + 1)
        }
    }

    /// Polish may have left something out. Balanced has all of it again, and is as it is.
    func testBalancedKeepsAllThatWasSaidAndHasNoNextStep() async {
        for style in [KeyboardModel.Way.raw, .polish] {
            dictate(after: "Hi Ram.", as: style)
            await choose(.balanced)
            XCTAssertEqual(box.before, "Hi Ram. " + balanced)
            let asked = MadeUpAnswers.asked
            await choose(.balanced)
            XCTAssertEqual(box.before, "Hi Ram. " + balanced)
            XCTAssertEqual(model.restyle?.way, .balanced)
            XCTAssertEqual(MadeUpAnswers.asked, asked)
        }
    }

    func testComingBackToAnOptionShowsItsLastVersionWithoutAskingAgain() async {
        dictate(after: "Hi Ram.")
        await choose(.polish)
        let polished = box.before
        XCTAssertNotEqual(polished, "Hi Ram. " + written)
        await choose(.balanced)
        XCTAssertEqual(box.before, "Hi Ram. " + balanced)
        let asked = MadeUpAnswers.asked
        await choose(.polish)
        XCTAssertEqual(box.before, polished)
        await choose(.raw)
        XCTAssertEqual(box.before, "Hi Ram. " + said)
        await choose(.balanced)
        XCTAssertEqual(box.before, "Hi Ram. " + balanced)
        await choose(.polish)
        XCTAssertEqual(box.before, polished)
        XCTAssertEqual(model.restyle?.versions[.polish]?.count, 2)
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
        dictate(as: .raw)
        await choose(.balanced) // the message is read for the first one, which takes about as long as a double tap may
        model.tapOption(.polish)
        await finish()
        model.tapOption(.polish)
        await finish()
        XCTAssertEqual(model.restyle?.versions[.polish]?.count, 1)
        model.tapOption(.raw) // another one is not a double tap
        await finish()
        XCTAssertEqual(model.restyle?.way, .raw)
        model.tapOption(.polish)
        await finish()
        try? await Task.sleep(for: .seconds(Design.Time.doubleTapMic + 0.05))
        model.tapOption(.polish)
        await finish()
        XCTAssertEqual(model.restyle?.versions[.polish]?.count, 2)
    }

    func testPolishAfterABalancedDictationAndBack() async {
        dictate(as: .balanced)
        await choose(.polish)
        XCTAssertEqual(box.before, "Could you send me the files from yesterday?")
        await choose(.balanced)
        XCTAssertEqual(box.before, balanced)
    }

    /// "10:30, no wait, 11:15": the time that was taken back can go. One that was written can't.
    func testATimeThatWasTakenBackCanGo() async {
        let corrected = "ok so the meeting is at 10:30, no wait, 11:15 on friday"
        for (way, first, second) in [(KeyboardModel.Way.polish, "The meeting is at 11:15 on Friday.", "Our meeting is on Friday at 11:15."),
                                     (.balanced, "OK, so the meeting is at 11:15 on Friday.", "OK, so the meeting is at 11:15 on Friday.")] {
            box.before = corrected
            model.setStyle(.raw)
            model.offerRestyle(inserted: corrected, raw: corrected, as: .raw)
            await choose(way)
            XCTAssertEqual(box.before, first)
            await choose(way)
            XCTAssertEqual(box.before, second)
            await choose(.raw)
            XCTAssertEqual(box.before, corrected)
        }
        // After Balanced, Polish starts from what is there
        box.before = "OK, so the meeting is at 11:15 on Friday."
        model.offerRestyle(inserted: box.before, raw: corrected, as: .balanced)
        await choose(.polish)
        XCTAssertEqual(box.before, "The meeting is at 11:15 on Friday.")
    }

    /// "… in Nepali" was said: the other option is in those letters as well.
    func testTheLettersThatWereAskedForStay() async {
        box.before = "मलाई भोलि phone गर है।"
        model.offerRestyle(inserted: box.before, raw: "malai bholi phone gara hai", script: .nepali, as: .balanced)
        await choose(.polish)
        XCTAssertEqual(box.before, "भोलि phone गर")
        await choose(.balanced)
        XCTAssertEqual(box.before, "मलाई भोलि phone गर है।")
        await choose(.raw)
        XCTAssertEqual(box.before, "malai bholi phone gara hai")
    }

    /// Always in one language: Raw is what was said, and the others are in it, also when the dictation was Raw.
    func testAlwaysInOneLanguageTheOthersAreInItToo() async {
        box.before = "malai bholi phone gara hai"
        model.offerRestyle(inserted: box.before, raw: box.before, script: .always(.english), as: .raw)
        await choose(.balanced)
        XCTAssertEqual(box.before, "Call me tomorrow, okay?")
        await choose(.polish)
        XCTAssertEqual(box.before, "Give me a call tomorrow, okay?")
        await choose(.raw)
        XCTAssertEqual(box.before, "malai bholi phone gara hai")
    }

    /// Each has its own letters, and iOS deletes some of them piece by piece: what goes in is what comes out, and nothing stays behind.
    func testEveryLanguageCanBeExchangedInTheBox() async {
        defer { MadeUpAnswers.answer = nil }
        for (language, balanced, polish) in [
            (WritingLanguage.hinglish, "Ghar pahunch ke call karna, theek hai?", "Ghar pahunch ke call karna."),
            (.hindi, "घर पहुँचकर call करना, ठीक है?", "घर पहुँचकर call करना।"),
            (.nepali, "घर पुगेपछि call गर है, हुन्छ?", "घर पुगेपछि call गर है।"),
            (.romanizedNepali, "Ghar pugepachi call gara hai, huncha?", "Ghar pugepachi call gara hai."),
            (.punjabi, "ਘਰ ਪਹੁੰਚ ਕੇ call ਕਰੀਂ, ਠੀਕ ਹੈ?", "ਘਰ ਪਹੁੰਚ ਕੇ call ਕਰੀਂ।"),
            (.kannada, "ಮನೆ ತಲುಪಿದ ಮೇಲೆ call ಮಾಡು, ಆಯ್ತಾ?", "ಮನೆ ತಲುಪಿದ ಮೇಲೆ call ಮಾಡು."),
            (.japanese, "家に着いたら電話してね、いい？", "家に着いたら電話して。"),
        ] {
            let said = "um call me when you reach home okay"
            box.before = said
            model.offerRestyle(inserted: said, raw: said, script: .always(language), as: .raw)
            for (way, text) in [(KeyboardModel.Way.balanced, balanced), (.polish, polish)] {
                MadeUpAnswers.answer = text
                await choose(way)
                XCTAssertEqual(box.before, text)
            }
            await choose(.raw)
            XCTAssertEqual(box.before, said)
        }
    }

    /// What replaces a text counts how often iOS has to delete. Too few leaves letters behind, too many takes the user's own.
    func testIOSDeletesEachLanguageAsItIsCounted() throws {
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        let field = UITextView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        window.addSubview(field)
        for (language, text) in TryOut.translated {
            field.text = "|" + text
            field.selectedRange = NSRange(location: field.text.utf16.count, length: 0)
            var count = 0
            while field.text.count > 1, count < 500 { field.deleteBackward(); count += 1 }
            XCTAssertEqual(count, TypingRules.deleteBackwardCount(for: text), language)
        }
    }

    /// Balanced was written in English, so Raw has to be as well: the dictation, and nothing else of the message. The second time it is
    /// there already. After a Raw dictation it is what was typed.
    func testRawIsInTheLanguageToo() async {
        for language in [WritingLanguage.english, .kannada] {
            let raw = RawText.write(TryOut.translated[language.title.uppercased()] ?? "")
            box.before = "yaar "
            box.insertText("Tell me which place you like.")
            model.offerRestyle(inserted: "Tell me which place you like.", raw: TryOut.spoken, script: .always(language), as: .balanced)
            let asked = MadeUpAnswers.asked
            await choose(.raw)
            XCTAssertEqual(box.before, "yaar " + raw)
            XCTAssertTrue(MadeUpAnswers.question.contains("Editing level: RAW"))
            await choose(.balanced)
            XCTAssertEqual(box.before, "yaar Tell me which place you like.")
            await choose(.raw)
            XCTAssertEqual(box.before, "yaar " + raw)
            XCTAssertEqual(MadeUpAnswers.asked, asked + 1)

            box.before = raw
            model.offerRestyle(inserted: raw, raw: TryOut.spoken, script: .always(language), as: .raw)
            await choose(.polish)
            await choose(.raw)
            XCTAssertEqual(box.before, raw)
        }
    }

    /// The same words can be in the message twice. Only the ones that were dictated are written again.
    func testRawChangesOnlyTheDictation() async {
        let raw = RawText.write(TryOut.translated["ENGLISH"] ?? ""), typed = " Thik cha, " + TryOut.spoken
        box.before = "yaar "
        box.after = typed
        box.insertText("Tell me which place you like.")
        model.offerRestyle(inserted: "Tell me which place you like.", raw: TryOut.spoken, script: .always(.english), as: .balanced)
        await choose(.raw)
        XCTAssertEqual(box.before + box.after, "yaar " + raw + typed)
        await choose(.balanced)
        XCTAssertEqual(box.before + box.after, "yaar Tell me which place you like." + typed)
    }

    /// Without one, Raw is what was said, and nobody is asked.
    func testRawAsksNobodyOtherwise() async {
        dictate(as: .balanced)
        let asked = MadeUpAnswers.asked
        await choose(.raw)
        XCTAssertEqual(box.before, said)
        XCTAssertEqual(MadeUpAnswers.asked, asked)
    }

    /// The choice is for what is said. What was typed by hand stays in its language.
    func testTypedTextIsNotTranslated() async {
        let defaults = UserDefaults.appGroup ?? .standard, earlier = AppSettings.load(from: defaults)
        defer { earlier.save(to: defaults) }
        var settings = earlier
        settings.writesIn = .kannada
        settings.save(to: defaults)
        box.before = "malai bholi phone gara hai"
        model.textDidChange()
        model.openStyles()
        XCTAssertNil(model.restyle?.script)
        await choose(.polish)
        XCTAssertEqual(box.before, "Malai bholi phone gara hai.")
    }

    /// Close the row, and the pill says what was chosen in it: one of the same three.
    func testThePillShowsWhatWasChosenInTheRow() async {
        for way in [KeyboardModel.Way.balanced, .raw, .polish] {
            dictate(as: way == .polish ? .raw : .polish)
            await choose(way)
            model.closeStyles()
            XCTAssertEqual(model.style, way)
            XCTAssertEqual(AppSettings.load(from: UserDefaults.appGroup ?? .standard).style, way)
        }
        var seen: [String] = []
        for _ in 0..<4 { seen.append(model.style.title); model.nextStyle() }
        XCTAssertEqual(seen, ["Polish", "Raw", "Balanced", "Polish"])
    }

    func testNothingFurtherLeavesTheOptionAsItWas() async {
        dictate()
        for _ in 0..<5 {
            await choose(.polish)
            model.mic = .idle // "Looks good" would be there for a moment
        }
        let text = box.before, count = model.restyle?.versions[.polish]?.count
        await choose(.polish)
        XCTAssertEqual(box.before, text)
        XCTAssertEqual(model.restyle?.versions[.polish]?.count, count)
        XCTAssertEqual(model.restyle?.way, .polish)
    }

    func testTheOptionsStayOnWhenTheAppStillSaysTheBoxIsEmpty() async {
        box.sticksWhenEmptied = true
        dictate()
        await choose(.polish)
        let once = box.before
        XCTAssertTrue(model.canProofread)
        XCTAssertEqual(model.shift, .off)
        await choose(.polish)
        XCTAssertNotEqual(box.before, once)
        await choose(.raw)
        XCTAssertEqual(box.before, said)
        XCTAssertTrue(model.canProofread)
    }

    /// Heard in Nepali letters, English words too: Raw is spelled once, and is there at once from then on.
    func testRawIsSpelledWhenItWasHeardInOtherLetters() async {
        let heard = LanguageCommand.parse("यो किबोर्ड रिडिजाइन गर्दै छु।"), raw = "yo keyboard redesign gardai chu"
        defer { MadeUpAnswers.answer = nil }
        MadeUpAnswers.answer = "रिडिजाइन = redesign"
        box.before = "Hi. Redesigning this keyboard."
        model.offerRestyle(inserted: "Redesigning this keyboard.", raw: heard.asSaid, heard: heard, as: .balanced)
        let asked = MadeUpAnswers.asked
        await choose(.raw)
        XCTAssertEqual(box.before, "Hi. " + raw)
        XCTAssertTrue(MadeUpAnswers.question.contains("You find the English words"))
        await choose(.balanced)
        XCTAssertEqual(box.before, "Hi. Redesigning this keyboard.")
        await choose(.raw)
        XCTAssertEqual(box.before, "Hi. " + raw)
        XCTAssertEqual(MadeUpAnswers.asked, asked + 1)
    }

    /// Without the internet the rules spell it, and the next time it is asked for again.
    func testRawIsAskedForAgainWhenThereWasNoAnswer() async {
        let heard = LanguageCommand.parse("यो किबोर्ड रिडिजाइन गर्दै छु।")
        defer { (MadeUpAnswers.answer, MadeUpAnswers.isOffline) = (nil, false) }
        MadeUpAnswers.answer = "रिडिजाइन = redesign"
        box.before = "Redesigning this keyboard."
        model.offerRestyle(inserted: "Redesigning this keyboard.", raw: heard.asSaid, heard: heard, as: .balanced)
        MadeUpAnswers.isOffline = true
        await choose(.raw)
        XCTAssertEqual(box.before, "yo keyboard ridijaina gardai chu")
        await choose(.balanced)
        MadeUpAnswers.isOffline = false
        await choose(.raw)
        XCTAssertEqual(box.before, "yo keyboard redesign gardai chu")
    }

    func testRawBringsBackWhatWasSaid() async {
        dictate(after: "Hi Ram.")
        await choose(.raw)
        XCTAssertEqual(box.before, "Hi Ram. " + said)
        await choose(.balanced)
        await choose(.polish)
        XCTAssertNotEqual(box.before, "Hi Ram. " + said)
        await choose(.raw)
        XCTAssertEqual(box.before, "Hi Ram. " + said)
    }

    func testTheCrossClosesTheRowAndLeavesTheText() async {
        dictate()
        await choose(.balanced)
        let text = box.before
        model.closeStyles()
        XCTAssertNil(model.restyle)
        XCTAssertEqual(box.before, text)
    }

    func testTheCrossStopsWhatIsBeingWritten() async {
        for moment in [20, 450] { // while it reads the message, and while it waits for the answer
            dictate()
            MadeUpAnswers.wait = 0.6
            model.choose(.balanced)
            try? await Task.sleep(for: .milliseconds(moment))
            model.closeStyles()
            XCTAssertNil(model.restyle)
            try? await Task.sleep(for: .milliseconds(900))
            XCTAssertEqual(box.before, written)
        }
    }

    func testTypingOrAnotherTextClosesTheRow() async {
        dictate()
        await choose(.balanced)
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
        await choose(.polish)
        let once = box.before
        XCTAssertNotEqual(once, typed)
        await choose(.polish)
        let twice = box.before
        XCTAssertNotEqual(twice, once)
        await choose(.balanced)
        XCTAssertEqual(box.before, typed, "Balanced starts from what was typed, and that was good already")
        model.mic = .idle // it says so for a moment
        let asked = MadeUpAnswers.asked
        await choose(.polish)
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
        await choose(.balanced)
        model.closeStyles()
        XCTAssertEqual(model.style, .balanced)
        model.mic = .idle // "Looks good" is there for a moment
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
        model.tapOption(.balanced)
        await finish()
        XCTAssertEqual(model.restyle?.way, .balanced)
    }

    func testThereIsNoRowForNothing() {
        type("")
        model.openStyles()
        XCTAssertNil(model.restyle)
    }
}
