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
