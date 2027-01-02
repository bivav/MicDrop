import DictationCore
import UIKit

/// Raw, while it is said: what is heard goes in at the cursor, only in the box the dictation started in. Nothing is taken back
/// meanwhile. When all of it was said, `KeyboardModel.settle` puts right what the line left out, or wrote differently.
@MainActor
final class LiveTyping {
    /// Of this dictation, to undo it as one.
    let id = UUID()
    /// Exactly what it put in the box, and at the end what `settle` made of it.
    var typed = ""
    private var shown = "" // the same, without the space before it
    private let line: any LiveLine
    let field: UUID?
    /// iOS paused the sound: words can be missing.
    private var hasGap = false
    /// "Mic drop, …" is an order: nothing of it is typed. Until it can't be one any more, the first words wait. After other words too:
    /// those are typed up to there.
    private var beginning = Trigger.Beginning.maybe
    private let box: () -> (any UITextDocumentProxy)?
    private let onTyped: (String, UUID) -> Void

    /// `box`: nil while nothing may be typed. `onTyped`: what just went in, and `id`.
    init(line: any LiveLine, field: UUID?, box: @escaping () -> (any UITextDocumentProxy)?, onTyped: @escaping (String, UUID) -> Void = { _, _ in }) {
        self.line = line
        self.field = field
        self.box = box
        self.onTyped = onTyped
        line.onText = { [weak self] in self?.hear($0) }
    }

    func open() { line.open() }
    func add(_ sound: Data) { line.add(sound) }
    func missed() { hasGap = true }

    /// Everything that was heard, or nil when the recording has to be used.
    func finish() async -> String? {
        let last = await line.finish()
        line.onText = nil
        return last.isWhole && !hasGap ? last.text : nil
    }

    func close() {
        line.onText = nil
        line.close()
    }

    func hear(_ all: String) {
        if beginning == .maybe { beginning = Trigger.beginning(of: all, whole: false) }
        guard beginning == .words, let next = next(in: Self.ready(Trigger.words(of: all).ready)), let box = box(), box.fieldID == field, box.selectedText?.isEmpty ?? true else { return }
        let more = typed.isEmpty ? TypingRules.textToInsert(dictated: next, before: box.documentContextBeforeInput) : next
        box.insertText(more)
        typed += more
        shown += next
        onTyped(more, id)
    }

    /// As Raw is written, in English letters. A Hindi or Nepali word is only ready when it is whole: how it is written depends on all of its letters.
    private static func ready(_ all: String) -> String {
        let last = all.lastIndex(where: \.isWhitespace)
        let isWhole = !EnglishLetters.missing(in: String(all[(last ?? all.startIndex)...]))
        // A space goes in with the next word
        let said = EnglishLetters.spellOut(isWhole ? all : String(all[..<(last ?? all.startIndex)]))
        return RawText.write(said.trimmingCharacters(in: .whitespacesAndNewlines), isGrowing: true)
    }

    /// What comes after `shown`, or nil when there is nothing more.
    private func next(in all: String) -> String? {
        if all.unicodeScalars.starts(with: shown.unicodeScalars) { // by scalar: an accent that comes later changes the last letter
            let more = String(all.unicodeScalars.dropFirst(shown.unicodeScalars.count))
            return more.isEmpty ? nil : more
        }
        // Whether it is Hindi or Nepali became clear later, and the words before are written differently: go on with the next one
        let words = all.split(whereSeparator: \.isWhitespace), known = shown.split(whereSeparator: \.isWhitespace).count
        return words.count > known ? " " + words[known...].joined(separator: " ") : nil
    }
}
