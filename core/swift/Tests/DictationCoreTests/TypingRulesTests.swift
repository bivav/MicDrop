import Testing
@testable import DictationCore

@Suite struct TypingRulesTests {
    @Test func insertsLeadingSpaceAfterWord() {
        #expect(TypingRules.textToInsert(dictated: "Sounds good", before: "ok") == " Sounds good")
    }

    @Test func noLeadingSpaceWhenBeforeEndsWithSpace() {
        #expect(TypingRules.textToInsert(dictated: "Sounds good", before: "ok ") == "Sounds good")
    }

    @Test func noLeadingSpaceAtFieldStart() {
        #expect(TypingRules.textToInsert(dictated: "Sounds good", before: nil) == "Sounds good")
        #expect(TypingRules.textToInsert(dictated: "Sounds good", before: "") == "Sounds good")
    }

    @Test(arguments: ["line\n", "(", "\"", "“", "'", "[", "{", "/", "-"])
    func noLeadingSpaceAfterOpeningOrSeparatorCharacter(before: String) {
        #expect(TypingRules.textToInsert(dictated: "Sounds good", before: before) == "Sounds good")
    }

    @Test func emptyDictationInsertsNothing() {
        #expect(TypingRules.textToInsert(dictated: "", before: "ok") == "")
    }

    @Test(arguments: [nil, "", "Hi. ", "Wow! ", "Really? ", "x\n", "x\n   "] as [String?])
    func autoCapitalizesAtSentenceStart(before: String?) {
        #expect(TypingRules.shouldAutoCapitalize(before: before))
    }

    @Test(arguments: ["hi ", "Hi."])
    func noAutoCapitalizeMidSentence(before: String) {
        #expect(!TypingRules.shouldAutoCapitalize(before: before))
    }

    @Test func doubleSpaceReplacesAfterWord() {
        #expect(TypingRules.doubleSpaceReplacement(before: "hello "))
    }

    @Test(arguments: ["hello. ", " ", nil] as [String?])
    func doubleSpaceNotReplacedInOtherCases(before: String?) {
        #expect(!TypingRules.doubleSpaceReplacement(before: before))
    }

    /// At a sentence's start shift is already on, so pressing it turns it off: held, it must still give capitals.
    @Test func holdingShiftAtASentenceStartTypesCapitals() {
        var shift = TypingRules.nextShift(after: .once, doubleTap: false)
        #expect(shift == .off)
        for _ in 0..<2 {
            shift = TypingRules.shiftBeforeCharacter(shift, shiftHeld: true)
            #expect(shift == .once)
            shift = TypingRules.shiftAfterCharacter(shift, shiftHeld: true)
        }
        #expect(TypingRules.shiftAfterHoldRelease(shift, typedDuringHold: true) == .off)
        #expect(TypingRules.shiftBeforeCharacter(.off, shiftHeld: false) == .off)
        #expect(TypingRules.shiftBeforeCharacter(.locked, shiftHeld: true) == .locked)
    }

    @Test func nextShiftFromOff() {
        #expect(TypingRules.nextShift(after: .off, doubleTap: false) == .once)
    }

    @Test func nextShiftFromOnce() {
        #expect(TypingRules.nextShift(after: .once, doubleTap: false) == .off)
    }

    @Test func nextShiftFromLocked() {
        #expect(TypingRules.nextShift(after: .locked, doubleTap: false) == .off)
    }

    @Test(arguments: [ShiftState.off, .once, .locked])
    func doubleTapLocksFromAnyState(state: ShiftState) {
        #expect(TypingRules.nextShift(after: state, doubleTap: true) == .locked)
    }

    @Test func shiftClearsAfterCharacterWhenOnce() {
        #expect(TypingRules.shiftAfterCharacter(.once) == .off)
    }

    @Test(arguments: [ShiftState.off, .locked])
    func shiftAfterCharacterKeepsOffAndLocked(state: ShiftState) {
        #expect(TypingRules.shiftAfterCharacter(state) == state)
    }
}

struct RestyleReplacementTests {
    private let inserted = " this is a fairly long dictated sentence that was inserted"

    @Test func exactSuffixMatches() {
        #expect(TypingRules.restyleReplacement(before: "Hi." + inserted, inserted: inserted, selected: nil) == TypingRules.deleteBackwardCount(for: inserted))
        #expect(TypingRules.restyleReplacement(before: "Hi." + inserted, inserted: inserted, selected: "") == TypingRules.deleteBackwardCount(for: inserted))
    }
    @Test func truncatedTailOfTwentyOrMoreMatches() {
        let tail = String(inserted.suffix(20))
        #expect(TypingRules.restyleReplacement(before: tail, inserted: inserted, selected: nil) == TypingRules.deleteBackwardCount(for: inserted))
    }
    @Test func truncatedTailUnderTwentyIsNil() {
        let tail = String(inserted.suffix(19))
        #expect(TypingRules.restyleReplacement(before: tail, inserted: inserted, selected: nil) == nil)
    }
    @Test func tailMismatchIsNil() {
        #expect(TypingRules.restyleReplacement(before: "Hi." + inserted + "x", inserted: inserted, selected: nil) == nil)
        #expect(TypingRules.restyleReplacement(before: "completely different text here", inserted: inserted, selected: nil) == nil)
    }
    @Test func selectionIsNil() {
        #expect(TypingRules.restyleReplacement(before: "Hi." + inserted, inserted: inserted, selected: "sentence") == nil)
    }
    @Test func emptyBeforeIsNil() {
        #expect(TypingRules.restyleReplacement(before: "", inserted: inserted, selected: nil) == nil)
        #expect(TypingRules.restyleReplacement(before: nil, inserted: inserted, selected: nil) == nil)
    }
    @Test func emojiCountsAsOneCharacter() {
        let text = " sounds good to me 👍🏽"
        #expect(TypingRules.restyleReplacement(before: "ok" + text, inserted: text, selected: nil) == 1 + TypingRules.deleteBackwardCount(for: " sounds good to me "))
    }
}

struct DeleteBackwardCountTests {
    @Test func ascii() { #expect(TypingRules.deleteBackwardCount(for: "hello") == 5) }
    @Test func precomposedAccent() { #expect(TypingRules.deleteBackwardCount(for: "\u{E9}") == 1) }
    @Test func crlf() { #expect(TypingRules.deleteBackwardCount(for: "\r\n") == 1) }
    @Test func skinTone() { #expect(TypingRules.deleteBackwardCount(for: "👍🏽") == 1) }
    @Test func zwjFamily() { #expect(TypingRules.deleteBackwardCount(for: "👨‍👩‍👧") == 1) }
    @Test func flag() { #expect(TypingRules.deleteBackwardCount(for: "🇳🇵") == 1) }
    @Test func vs16Heart() { #expect(TypingRules.deleteBackwardCount(for: "❤️") == 1) }
    @Test func devanagariByScalar() {
        let t = "खस्छौ"
        #expect(TypingRules.deleteBackwardCount(for: t) == t.unicodeScalars.count)
        #expect(t.unicodeScalars.count > t.count)
    }
    @Test func mixed() {
        #expect(TypingRules.deleteBackwardCount(for: "Bro यार 😂") == 4 + "यार".unicodeScalars.count + 1 + 1)
    }

    @Test func restyleReplacementRecomputesSpacingWhenContextIsComplete() {
        #expect(TypingRules.restyleReplacementText("Sounds good.", inserted: " sounds good", before: "see you. sounds good")
                == " Sounds good.")
        #expect(TypingRules.restyleReplacementText("Hi.", inserted: "hi", before: "hi") == "Hi.")
        #expect(TypingRules.restyleReplacementText("Hi.", inserted: "hi", before: "(hi") == "Hi.")
    }

    @Test func restyleReplacementKeepsLeadingSpaceWhenContextIsTruncated() {
        let inserted = " sounds good, talk to you tomorrow then"
        let truncated = String(inserted.suffix(25))
        #expect(TypingRules.restyleReplacement(before: truncated, inserted: inserted, selected: nil) != nil)
        #expect(TypingRules.restyleReplacementText("Sounds good.", inserted: inserted, before: truncated) == " Sounds good.")
        #expect(TypingRules.restyleReplacementText("Sounds good.", inserted: "sounds good, talk to you tomorrow",
                                                   before: "good, talk to you tomorrow") == "Sounds good.")
    }
}
