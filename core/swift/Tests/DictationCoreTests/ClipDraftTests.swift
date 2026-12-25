import Foundation
import Testing
@testable import DictationCore

struct ClipDraftTests {
    private func draft(_ text: String) -> ClipDraft { ClipDraft(id: UUID(), text: text) }

    @Test func typesAtTheCursor() {
        var draft = draft("Meeting at 3")
        #expect(draft.cursor == 12)
        draft.deleteBackward()
        draft.insert("4 pm")
        #expect(draft.text == "Meeting at 4 pm")
        draft.moveCursor(to: 0)
        draft.insert("🎉 ")
        #expect(draft.text == "🎉 Meeting at 4 pm" && draft.before == "🎉 " && draft.cursor == 3)
        draft.moveCursor(to: 0)
        draft.deleteBackward()
        #expect(draft.text == "🎉 Meeting at 4 pm")
    }

    @Test func theCursorIsNeverInsideACharacter() {
        var draft = draft("a👍🏽b")
        for at in 1...4 {
            draft.moveCursor(to: at)
            #expect(draft.before == "a" && draft.after == "👍🏽b")
        }
        draft.moveCursor(to: 5)
        #expect(draft.before == "a👍🏽")
        draft.moveCursor(to: 99)
        #expect(draft.after.isEmpty)
        draft.moveCursor(to: -1)
        #expect(draft.before.isEmpty)
    }

    /// An emoji goes at once. In Nepali a vowel sign goes first, then its letter, as in any text box.
    @Test func deletesLikeATextBox() {
        var draft = draft("कि👨‍👩‍👧")
        draft.deleteBackward()
        #expect(draft.text == "कि")
        draft.deleteBackward()
        #expect(draft.text == "क")
        draft.deleteBackward()
        #expect(draft.text.isEmpty)
    }

    @Test func deletesAWord() {
        var draft = draft("See you  later ")
        draft.deleteWord()
        #expect(draft.text == "See you  ")
        draft.deleteWord()
        #expect(draft.text == "See ")
        draft.deleteWord()
        draft.deleteWord()
        #expect(draft.text.isEmpty)
    }

    @Test func onlySpaceOrTooMuchCannotBeSaved() {
        #expect(draft("one").canBeSaved)
        #expect(!draft(" \n ").canBeSaved && !draft("").canBeSaved)
        #expect(draft(String(repeating: "a", count: 10_000)).canBeSaved)
        #expect(!draft(String(repeating: "a", count: 10_001)).canBeSaved)
    }
}
