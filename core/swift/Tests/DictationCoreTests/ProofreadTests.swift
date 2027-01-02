import Foundation
import Testing
@testable import DictationCore

@Suite struct TypedRunTests {
    @Test func mirrorsInsertsAndDeletes() {
        var run = TypedRun()
        run.insert("helo")
        run.insert(" ")
        run.insert("thre")
        run.deleteBackward()
        #expect(run.text == "helo thr")
        run.deleteBackward(20)
        #expect(run.text == "")
    }

    @Test func replacementKeepsSurroundingWhitespace() {
        let run = TypedRun(" i dont no \n")
        #expect(run.core == "i dont no")
        #expect(run.replacement(fixed: "I don't know") == " I don't know \n")
        #expect(run.replacement(fixed: "  I don't know.\n") == " I don't know. \n")
    }

    @Test func longRunDropsFrontAtWordBoundary() {
        var run = TypedRun()
        for _ in 0..<300 { run.insert("abcd ") }  // 1500 characters
        #expect(run.text.count <= TypedRun.maxLength)
        #expect(run.text.hasPrefix(" abcd"))
    }

    @Test func runIsReplaceableByRestyleRules() {
        // The keyboard replaces the run with the same delete-count logic as re-style.
        let run = TypedRun(" helo there")
        #expect(TypingRules.restyleReplacement(before: "Earlier text helo there", inserted: run.text, selected: nil)
                == run.text.count)
        #expect(TypingRules.restyleReplacement(before: "Earlier text helo ther", inserted: run.text, selected: nil)
                == nil)
    }
}

/// A text field that shows a keyboard what iOS does: up to two sentences before the cursor, and the rest of the
/// sentence after it, with nothing past a line break.
@MainActor private final class FakeField: FieldCursor {
    private let units: [UInt16]
    private(set) var cursor: Int
    /// What a move of 1 really does; apps with their own text fields don't always count alike.
    var step = 1
    var showsNothingAfterReturn = false

    init(_ text: String, cursor: Int? = nil) {
        units = Array(text.utf16)
        self.cursor = cursor ?? units.count
    }

    private func text(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }

    private func sentenceEnds(_ s: String) -> [String.Index] {
        s.indices.filter { i in
            let next = s.index(after: i)
            return s[i].isNewline || (s[i] == " " && i > s.startIndex && ".!?".contains(s[s.index(before: i)])) || next == s.endIndex
        }.map { s.index(after: $0) }
    }

    var before: String? {
        let all = text(0..<cursor)
        if showsNothingAfterReturn, all.last == "\n" { return nil }
        let ends = sentenceEnds(all)
        return all.isEmpty ? nil : ends.count > 2 ? String(all[ends[ends.count - 3]...]) : all
    }

    var after: String? {
        let all = text(cursor..<units.count)
        guard let end = sentenceEnds(all).first, all.first?.isNewline == false else { return nil }
        return String(all[..<end].prefix { !$0.isNewline })
    }

    func move(by offset: Int) async -> Bool {
        let old = cursor
        cursor = min(units.count, max(0, cursor + offset * step))
        return cursor != old
    }
}

/// A box in a web page, as Safari shows it.
@MainActor private final class WebField: FieldCursor {
    private let letters: [Character]
    private(set) var cursor: Int
    /// Between paragraphs with a margin two returns are shown, and the cursor passes them as one.
    var showsMargins = false
    /// Where a selection ends that begins at the cursor.
    var selectedEnd: Int?

    init(_ text: String, cursor: Int) {
        letters = Array(text)
        self.cursor = cursor
    }

    var before: String? {
        var words = 0, first = cursor
        while first > 0, words < 10 {
            first -= 1
            if !letters[first].isWhitespace, first == 0 || letters[first - 1].isWhitespace { words += 1 }
        }
        let shown = String(letters[first..<cursor])
        let isAfterReturn = first > 0 && letters[first - 1].isNewline && shown.contains { !$0.isWhitespace }
        let all = (isAfterReturn ? "\n " : "") + shown
        return all.isEmpty ? nil : showsMargins ? all.replacingOccurrences(of: "\n", with: "\n\n") : all
    }

    var after: String? {
        var words = 0
        let shown = letters[cursor...].prefix { if $0 == " " { words += 1 }; return words < 10 && !$0.isNewline }
        return shown.isEmpty ? nil : String(shown)
    }

    func move(by offset: Int) async -> Bool {
        if let end = selectedEnd {
            cursor = end
            selectedEnd = nil
        }
        guard offset != 0, (0...letters.count).contains(cursor + offset) else { return false }
        cursor += offset
        return true
    }
}

@MainActor @Suite struct MessageToFixTests {
    nonisolated static let long = "Hi 👨‍👩‍👧 teh café is open 👍🏽. Second sentence teh. Third one.\n\nSee you tomorow at teh station 🎉.\nकस्तो छ teh end"

    nonisolated static let pages = [long, "Hi Ravi,\n\nThe parcel left today. It should reach you on Friday 🙂\n\nThanks\n",
                                    "- item\n- item\n\n\n- item\n  - Kal हम सुबह मिलेंगे 🙂🙂 👨‍👩‍👧\n\n"]

    @Test func readsTheWholeMessageFromAnyCursorPosition() async {
        let characters = Array(Self.long)
        for i in 0...characters.count {
            let field = FakeField(Self.long, cursor: String(characters[..<i]).utf16.count)
            #expect(await MessageToFix.read(field) == Self.long)
            #expect(field.cursor == Self.long.utf16.count)
        }
    }

    @Test func readsShortAndEmptyText() async {
        #expect(await MessageToFix.read(FakeField("k")) == "k")
        #expect(await MessageToFix.read(FakeField("")) == "")
        #expect(await MessageToFix.read(FakeField("helo\n")) == "helo\n")
    }

    @Test func leavesAttachmentsAlone() async {
        let text = "see ths\u{FFFC} nice pictuer rite\u{FFFC}more"
        let field = FakeField(text, cursor: 12)
        #expect(await MessageToFix.read(field) == " nice pictuer rite")
        #expect(field.cursor == " nice pictuer rite".utf16.count + 8)
        #expect(MessageToFix.visiblePart("see ths\u{FFFC} nice") == " nice")
    }

    @Test func takesOnlyTheNearbyPartOfALongText() async throws {
        let sentence = "This is a sentence that goes on for a while. "
        let text = String(repeating: sentence, count: 200)
        let field = FakeField(text, cursor: sentence.count * 100)
        let message = try #require(await MessageToFix.read(field))
        #expect(message.hasPrefix("This is"))
        #expect((MessageToFix.maxLength..<MessageToFix.maxLength + 100).contains(message.count))
        #expect(field.cursor < sentence.count * 100 + MessageToFix.maxAhead + 100)
    }

    /// For an order: all of it, and where the cursor was, so that what was said goes there.
    @Test func aLongTextCanBeReadWhole() async throws {
        let text = String(repeating: "This is a sentence that goes on for a while.\n", count: 200)
        let place = text.index(text.startIndex, offsetBy: 3000)
        let field = FakeField(text, cursor: 3000)
        let reading = try #require(await MessageToFix.read(field, upTo: 10_000, ahead: 10_000))
        #expect(reading.text == text && reading.isWhole && reading.ahead == text.count - 3000)
        #expect(reading.with("NEW") == text[..<place] + "NEW" + text[place...])
        let part = try #require(await MessageToFix.read(FakeField(text, cursor: 3000), upTo: 4000, ahead: 1000))
        #expect(!part.isWhole && text.contains(part.text))
        #expect(try #require(await MessageToFix.read(FakeField("k"), upTo: 100, ahead: 100)).isWhole)
        #expect(try #require(await MessageToFix.read(FakeField("a\nb", cursor: 0), upTo: 100, ahead: 100)) == .init(text: "a\nb", ahead: 3, moved: 3))
    }

    /// Measured in Safari: ten words on each side, an emoji counts as one, a move past the end does nothing, and a space too many
    /// where what is shown begins with a return.
    @Test(arguments: MessageToFixTests.pages, [false, true])
    func readsAWebPage(text: String, hasMargins: Bool) async throws {
        let text = hasMargins ? text.replacingOccurrences(of: "\n+", with: "\n", options: .regularExpression) : text
        for i in 0...text.count {
            let page = WebField(text, cursor: i)
            page.showsMargins = hasMargins
            let reading = try #require(await MessageToFix.read(page, upTo: 10_000, ahead: 10_000), "from \(i)")
            #expect(reading.text == text && reading.isWhole && reading.ahead == text.count - i)
            #expect(page.cursor == text.count)
            _ = reading.moved == 0 ? true : await page.move(by: -reading.moved)
            #expect(page.cursor == i)
        }
    }

    /// iOS tells only the first and the last sentence of a long selection.
    @Test func readsAllThatIsSelected() async throws {
        let text = "Hi Ravi.\nIt left today. It will reach you soon. Call me then.\nIt left today. Thanks!\nBye"
        func read(_ from: Int, _ to: Int, showing shown: String) async -> String? {
            let page = WebField(text, cursor: from), before = page.before ?? ""
            page.selectedEnd = to
            let reading = await MessageToFix.readSelection(page, showing: shown, after: before, upTo: 1000)
            #expect(page.cursor == to)
            return reading?.text
        }
        let letters = Array(text)
        for (from, to, shown) in [(9, 61, "It left today.  Call me then."), (3, 84, "Ravi.\n It left today. Thanks!"), (0, 88, "Hi Ravi.\n Bye"),
                                  (9, 44, "It left today. It will reach you so")] {
            #expect(await read(from, to, showing: shown) == String(letters[from..<to]), "\(shown)")
        }
        #expect(await read(9, 61, showing: "Something else.  Call me then.") == nil)
        for text in ["left today", "It left today.", "Kal milte hain\n"] { #expect(!MessageToFix.mayBeCut(text)) }
        for text in ["It left today.  Bye", "Hi\nBye", "Left today. It will", "ठीक है। कल", String(repeating: "word ", count: 80)] { #expect(MessageToFix.mayBeCut(text)) }
    }

    /// Some apps show nothing at all after a return.
    @Test func readsAnAppThatShowsNothingAfterAReturn() async throws {
        let text = "Hi Ravi,\n\nit left today\nThanks\n"
        for i in 0...text.count {
            let field = FakeField(text, cursor: i)
            field.showsNothingAfterReturn = true
            #expect(try #require(await MessageToFix.read(field, upTo: 100, ahead: 100), "from \(i)").text == text)
            #expect(field.cursor == text.count)
        }
    }

    @Test func givesUpWhenTheAppMovesTheCursorDifferently() async {
        let field = FakeField(Self.long, cursor: 30)
        field.step = 2
        #expect(await MessageToFix.read(field) == nil)
        let stuck = FakeField(Self.long, cursor: 30)
        stuck.step = 0
        #expect(await MessageToFix.read(stuck) == nil)
        #expect(stuck.cursor == 30)
    }

    @Test func needsALetter() {
        #expect(!MessageToFix.isWorthFixing("  12 👍 "))
        #expect(MessageToFix.isWorthFixing("k"))
    }

    @Test(arguments: [
        ("Hi @Sam, i dont no", "Hi @Sam, I don't know", 9, "I don't know"),
        ("same", "same", 0, ""),
        ("ok 👨‍👩‍👧 teh", "ok 👨‍👩‍👧 the", 2, "he"),
        ("ok 👍🏽", "ok 👍", 1, "👍"),
        ("helo", "helo there", 0, " there"),
        ("okk", "ok", 1, ""),
    ])
    func editTouchesOnlyWhatChanged(old: String, new: String, deletes: Int, insert: String) {
        let edit = MessageToFix.edit(from: old, to: new)
        #expect(edit.deleteCount == deletes)
        #expect(edit.insert == insert)
    }
}

@Suite struct ProofreadPromptTests {
    @Test func promptKeepsToneAndRomanizedWords() {
        let p = ProofreadPrompt.system
        #expect(p.contains("Never rephrase"))
        #expect(p.contains("gonna"))
        #expect(p.contains("Romanized Nepali or Hindi"))
        #expect(p.contains("keep it lowercase"))
        #expect(p.contains("never answer it"))
        #expect(ProofreadPrompt.userMessage(for: "hi") == "<text>\nhi\n</text>")
    }

    /// "Fix fices your grammer" came back with only "grammer" corrected.
    @Test func promptAsksForEveryWordButLeavesNepaliAlone() {
        let p = ProofreadPrompt.system
        #expect(p.contains("Check every word"))
        #expect(p.contains("not a real word"))
        #expect(p.contains("never replace them with English words that look similar"))
    }

    @Test func plausibilityRejectsRewritesAndReplies() {
        #expect(ProofreadPrompt.isPlausible(original: "i dont no wat u mean", fixed: "I don't know what u mean"))
        #expect(ProofreadPrompt.isPlausible(original: "ok", fixed: "Ok."))
        #expect(!ProofreadPrompt.isPlausible(original: "whats the capital of france",
                                             fixed: "The capital of France is Paris, a city known for the Eiffel Tower and great food."))
        #expect(!ProofreadPrompt.isPlausible(original: "can u send me the files from yesterday pls", fixed: "Sure"))
        #expect(!ProofreadPrompt.isPlausible(original: "hello", fixed: ""))
    }
}
