import DictationCore
import UIKit

/// Raw, while it is said: what is heard goes in at the cursor, only in the box the dictation started in. Nothing is taken back
/// meanwhile. When all of it was said, `KeyboardModel.settle` puts right what the line left out.
@MainActor
final class LiveTyping {
    /// Of this dictation, to undo it as one.
    let id = UUID()
    /// Exactly what it put in the box, and at the end what `settle` made of it.
    var typed = ""
    private var heard = ""
    private let line: any LiveLine
    let field: UUID?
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

    /// Everything that was heard, or nil when the recording has to be used.
    func finish() async -> String? {
        let last = await line.finish()
        line.onText = nil
        return last.isWhole ? last.text : nil
    }

    func close() {
        line.onText = nil
        line.close()
    }

    func hear(_ all: String) {
        // A space goes in with the next word
        let all = all.trimmingCharacters(in: .whitespacesAndNewlines)
        // By scalar: a vowel sign that comes later changes the last letter
        guard all.unicodeScalars.count > heard.unicodeScalars.count, all.unicodeScalars.starts(with: heard.unicodeScalars),
              let box = box(), box.fieldID == field, box.selectedText?.isEmpty ?? true else { return }
        let more = typed.isEmpty ? TypingRules.textToInsert(dictated: all, before: box.documentContextBeforeInput)
            : String(all.unicodeScalars.dropFirst(heard.unicodeScalars.count))
        box.insertText(more)
        typed += more
        heard = all
        onTyped(more, id)
    }
}
