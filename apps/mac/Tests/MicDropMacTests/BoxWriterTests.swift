import Foundation
import Testing
@testable import MicDropMac

struct PhrasesTests {
    /// Every word comes by itself. What is written, and whether it was translated.
    private func pieces(_ said: String, english: Bool = true) -> [String] {
        var phrases = Phrases(english: english), heard = "", written: [String] = []
        func write(_ stands: Bool) {
            while let piece = phrases.next(heard, stands: stands) { written.append((piece.isReady ? "" : "→ ") + piece.text); phrases.take(piece) }
        }
        for word in said.split(separator: " ") { heard += (heard.isEmpty ? "" : " ") + word; write(false) }
        write(true)
        #expect(phrases.used == heard.count)
        return written
    }

    @Test func hindiIsTranslatedPhraseByPhrase() {
        #expect(pieces("कल की meeting cancel कर दो, मैं नहीं आ पाऊँगा। परसों मिलते हैं") == ["→ कल की meeting cancel कर दो,", "→ मैं नहीं आ पाऊँगा।", "→ परसों मिलते हैं"])
    }

    @Test func englishIsWrittenWordByWord() {
        let written = pieces("Please send me the final numbers before Friday.")
        #expect(written.count > 4 && written.allSatisfy { !$0.hasPrefix("→") })
        #expect(written.joined(separator: " ") == "Please send me the final numbers before Friday.")
    }

    @Test func bothInOneSentence() {
        let written = pieces("मैंने देख लिया है। But the button on the page is still too small. उसको बड़ा कर दो।")
        #expect(written.first == "→ मैंने देख लिया है।" && written.last == "→ उसको बड़ा कर दो।")
        #expect(written.dropFirst().dropLast().joined(separator: " ") == "But the button on the page is still too small.")
    }

    /// The letters are the same as in English, the words aren't.
    @Test func hinglishInEnglishLettersIsTranslatedToo() {
        #expect(pieces("yaar mujhe kal subah tak batana zaroor, theek hai").allSatisfy { $0.hasPrefix("→") })
    }

    @Test func aSentenceWithoutAnEndIsCut() {
        let long = (1...30).map { _ in "शब्द" }.joined(separator: " ")
        #expect(pieces(long).count == 3)
    }

    @Test func aCommaAfterTwoWordsIsNoPhrase() { #expect(pieces("अच्छा सुनो, कल मिलते हैं।") == ["→ अच्छा सुनो, कल मिलते हैं।"]) }

    @Test func aNumberIsNotCut() { #expect(pieces("मुझे दस हज़ार रुपए यानी 10,000.50 चाहिए") == ["→ मुझे दस हज़ार रुपए यानी 10,000.50 चाहिए"]) }

    @Test func asItWasSaidEveryWordCounts() { #expect(pieces("कल meeting है", english: false) == ["कल", "meeting", "है"]) }

    /// The last word may still grow.
    @Test func halfAWordWaits() {
        #expect(Phrases(english: false).next("mee", stands: false) == nil)
        #expect(Phrases(english: false).next("mee", stands: true)?.text == "mee")
        #expect(Phrases(english: true).next("  ", stands: true) == nil)
    }
}

struct BoxTextTests {
    private func text(_ written: String, _ said: String = "x", at: TimeInterval = 100) -> BoxText { BoxText(place: Place(app: 1), said: said, written: written, at: at) }

    /// Whoever thinks for a minute in the middle of a sentence goes on with that sentence.
    @Test func aSentenceThatIsNotOverGoesOn() {
        #expect(text("I was thinking that maybe if we").goesOn(at: 200))
        #expect(text("So I think we should.").goesOn(at: 110))
        #expect(!text("So I think we should.").goesOn(at: 200))
        #expect(!text("").goesOn(at: 101) && !text(" ").goesOn(at: 101))
    }

    @Test func aLongTextIsNotLookedAtForever() {
        #expect(!text("One. Two.", String(repeating: "x", count: 700)).goesOn(at: 101))
        #expect(!text("and then", String(repeating: "x", count: 2000)).goesOn(at: 101))
    }

    @Test func onlyWhatIsDifferentIsWrittenAgain() {
        #expect(BoxText.change("So I think we should. launch it", to: "So I think we should launch it.") == (". launch it", " launch it."))
        #expect(BoxText.change("one", to: "one two") == ("", " two"))
        #expect(BoxText.change("one two", to: "one") == (" two", ""))
        #expect(BoxText.change("same", to: "same") == ("", ""))
        #expect(BoxText.change("👩‍👩‍👧 a", to: "👩‍👩‍👦 a") == ("👩‍👩‍👧 a", "👩‍👩‍👦 a")) // never half a letter
    }

    @Test func aSpaceGoesBetween() {
        #expect(BoxText.joined("", "one") == "one")
        #expect(BoxText.joined("one", "two") == "one two")
        #expect(BoxText.joined("one ", "two") == "one two")
        #expect(BoxText.joined("one", ", two") == "one, two")
    }

    @Test func everyKindOfSpaceIsTheSame() { #expect("a\u{00A0}b\nc".evenly == "a b c" && "a  b".evenly != "a b".evenly) }
}

struct SoundTapTests {
    private final class Heard: @unchecked Sendable { var sound = Data() }

    /// The word had begun already when it was recognised as one.
    @Test func theLastMomentGoesAlong() {
        let tap = SoundTap(), heard = Heard(), second = Int(LiveWords.rate) * 2
        tap.add(Data(repeating: 1, count: second * 3))
        tap.add(Data(repeating: 2, count: second / 2))
        tap.pass { heard.sound += $0 }
        #expect(heard.sound.count == Int(SoundTap.before * LiveWords.rate) * 2 && heard.sound.suffix(second / 2).allSatisfy { $0 == 2 })
        tap.add(Data([3, 3]))
        #expect(heard.sound.suffix(2) == Data([3, 3]))
        tap.pass(to: nil)
        tap.add(Data([4, 4]))
        #expect(heard.sound.suffix(2) == Data([3, 3]))
        let next = Heard()
        tap.pass { next.sound += $0 }
        #expect(next.sound == Data([4, 4])) // and nothing twice
    }

    @Test func itIsShorterThanAPause() { #expect(SoundTap.before < PauseFinder.pause) }
}

struct FixPromptTests {
    @Test func whatIsWrittenAlreadyGoesAlong() {
        #expect(MacPrompt.text(written: "") == MacPrompt.text())
        let prompt = MacPrompt.text(written: "So I <b> think")
        #expect(prompt.contains("<written>So I (b> think</written>") && prompt.hasPrefix(MacPrompt.text()))
        #expect(MacPrompt.phrase(after: "कल", written: "Tomorrow").contains("<written>Tomorrow</written>"))
        #expect(!MacPrompt.phrase(after: "", written: "").contains("<written>"))
    }

    @MainActor @Test func bothAreOffUntilTheyAreTurnedOn() throws {
        let name = "micdrop-test-" + UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let choices = ChoiceStore(defaults: defaults)
        #expect(!choices.listensInBoxes && !choices.typesAlong && !choices.fixesAtPause)
        choices.listensInBoxes = true // doesn't bring them along
        #expect(!choices.typesAlong && !choices.fixesAtPause)
        choices.typesAlong = true
        #expect(!choices.fixesAtPause)
        choices.fixesAtPause = true
        let next = ChoiceStore(defaults: defaults)
        #expect(next.typesAlong && next.fixesAtPause)
    }
}
