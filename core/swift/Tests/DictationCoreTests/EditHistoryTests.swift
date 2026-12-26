import Foundation
import Testing
@testable import DictationCore

/// Undo and redo, in a box that only the test and the keyboard change.
@Suite struct EditHistoryTests {
    /// Changes the text the way the keyboard does, and tells the history.
    private final class Box {
        var before: String, after = ""
        private(set) var history = EditHistory()

        init(before: String = "", history: EditHistory = EditHistory()) { (self.before, self.history) = (before, history) }

        func change(_ inserted: String, deleting count: Int = 0, as kind: EditHistory.Kind = .typing) {
            let removed = TypingRules.deleted(by: count, from: before)
            before = String(String.UnicodeScalarView(before.unicodeScalars.dropLast(removed.unicodeScalars.count)))
            history.add(removed: removed, inserted: inserted, after: before, before: after, as: kind)
            before += inserted
        }

        func type(_ text: String) { for key in text { change(String(key)) } }
        func delete(_ count: Int = 1) { for _ in 0..<count { change("", deleting: 1, as: .deleting) } }

        /// False when there is nothing to undo.
        func undo() -> Bool {
            guard let step = history.undoable(before: before, after: after) else { return false }
            put(step.removed, for: step.inserted)
            history.undo()
            return true
        }

        func redo() -> Bool {
            guard let step = history.redoable(before: before, after: after) else { return false }
            put(step.inserted, for: step.removed)
            history.redo()
            return true
        }

        private func put(_ new: String, for old: String) {
            before = String(String.UnicodeScalarView(before.unicodeScalars.dropLast(old.unicodeScalars.count))) + new
        }

        /// All that Undo brings back, the first tap first.
        func undoAll() -> [String] {
            var all: [String] = []
            while undo() { all.append(before) }
            return all
        }
    }

    @Test func wordByWord() {
        let box = Box()
        box.type("Hi Ram, see you")
        #expect(box.undoAll() == ["Hi Ram, see ", "Hi Ram, ", "Hi ", ""])
        var again: [String] = []
        while box.redo() { again.append(box.before) }
        #expect(again == ["Hi ", "Hi Ram, ", "Hi Ram, see ", "Hi Ram, see you"])
    }

    @Test func aCorrectionBelongsToItsWord() {
        let box = Box()
        box.type("Hi thsi")
        box.delete(2)
        box.type("is")
        #expect(box.undoAll() == ["Hi ", ""])
    }

    @Test func whatWasDeletedComesBackAtOnce() {
        let box = Box()
        box.type("Hi Ram")
        box.delete(6)
        #expect(box.before == "")
        #expect(box.undoAll() == ["Hi Ram", "Hi ", ""])
        #expect(box.redo() && box.redo() && box.redo())
        #expect(box.before == "")

        let other = Box(before: "It was here already")
        other.delete(12)
        other.type("x")
        #expect(other.undoAll() == ["It was ", "It was here already"])
    }

    @Test func aDictationAndARewriteAreOneStepEach() {
        let box = Box(before: "Hi Ram.")
        let said = UUID(), shorter = UUID()
        for piece in [" um", " so", " let's meet"] { box.change(piece, as: .whole(said)) } // live
        box.change(" let's meet up", deleting: 11, as: .whole(said)) // put right at the end
        box.change("Meet up?", deleting: box.before.count, as: .whole(shorter))
        #expect(box.undoAll() == ["Hi Ram. um so let's meet up", "Hi Ram."])
        #expect(box.redo() && box.before == "Hi Ram. um so let's meet up")
        #expect(box.redo() && box.before == "Meet up?")
        #expect(!box.redo())
    }

    @Test func aCancelledDictationIsNoStep() {
        let box = Box()
        box.type("Hi")
        let said = UUID()
        box.change(" um", as: .whole(said))
        box.change("", deleting: 3, as: .whole(said))
        #expect(box.undoAll() == [""])
    }

    @Test func suggestionsAndSwipesAreWords() {
        let box = Box()
        box.type("see y")
        box.change("you ", deleting: 1) // picked
        box.change("tomorrow ") // swiped
        box.change("today ", deleting: 9) // the other word was meant
        box.change(".", deleting: 1)
        #expect(box.before == "see you today.")
        #expect(box.undoAll() == ["see you ", "see ", ""])
    }

    @Test func aNewKeyForgetsWhatWasUndone() {
        let box = Box()
        box.type("one two")
        #expect(box.undo())
        box.type("x")
        #expect(!box.redo())
        #expect(box.undoAll() == ["one ", ""])
    }

    @Test func nothingHappensToOtherText() {
        let box = Box()
        box.type("see you")
        box.before = "" // sent
        #expect(!box.undo())
        (box.before, box.after) = ("see yo", "u") // the cursor moved
        #expect(!box.undo())
        (box.before, box.after) = ("see you all", "") // something was pasted
        #expect(!box.undo())
        box.before = "see you"
        #expect(box.undo())
        box.before = "seen "
        #expect(!box.redo())
    }

    @Test func aMovedCursorStartsAnotherStep() {
        let box = Box()
        box.type("ab")
        (box.before, box.after) = ("a", "b")
        box.type("x")
        #expect(box.undo() && box.before == "a")
        #expect(!box.undo()) // the rest is not where the cursor is
        (box.before, box.after) = ("ab", "")
        #expect(box.undo() && box.before == "")
    }

    @Test func aLongTextOfWhichTheAppShowsLittle() {
        let box = Box(before: String(repeating: "word ", count: 100))
        box.change("a dictation that is rather long", as: .whole(UUID()))
        let whole = box.before
        box.before = String(whole.suffix(24))
        #expect(box.history.undoable(before: box.before, after: "")?.inserted == "a dictation that is rather long")
        box.before = "long" // too little to be sure
        #expect(!box.undo())
    }

    @Test func aReturnAfterWhichTheAppShowsNothing() {
        let box = Box()
        box.type("Hi\n")
        #expect(box.history.undoable(before: "", after: "")?.inserted == "Hi\n")
    }

    /// Nothing is shown before the cursor there either, but what follows says that it is another place.
    @Test func theStartOfAnotherLineIsNotAfterMyReturn() {
        let box = Box()
        box.type("one\ntwo\n")
        #expect(box.history.undoable(before: "", after: "two\n") == nil)
        #expect(box.history.undoable(before: "", after: "one\ntwo\n") == nil)
    }

    /// The app shows only the last line of what was replaced, but the keyboard knows all of it.
    @Test func aReplacedTextOfWhichTheAppShowsTheLastLine() {
        var history = EditHistory()
        let old = "hi anna,\nthe meeting is at 5\nbring the slides", new = "Meeting at 5, bring the slides"
        history.add(removed: old, inserted: new, after: "", before: "", as: .whole(UUID()))
        #expect(history.undoable(before: new, after: "")?.removed == old)
    }

    @Test func vowelSignsAndEmoji() {
        #expect(TypingRules.deleted(by: 1, from: "की") == "\u{0940}")
        #expect(TypingRules.deleted(by: 2, from: "x की") == "की")
        #expect(TypingRules.deleted(by: 1, from: "Hi 👨‍👩‍👧") == "👨‍👩‍👧")
        #expect(TypingRules.deleted(by: 9, from: "Hi") == "Hi")
        let box = Box()
        for scalar in "नमस्ते".unicodeScalars { box.change(String(scalar)) }
        box.delete(2)
        #expect(box.undoAll() == ["नमस्ते", ""])
    }
}
