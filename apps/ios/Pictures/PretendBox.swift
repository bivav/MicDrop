import DictationCore
import UIKit

/// Where the keyboard is, in tests.
@MainActor final class PretendHost: KeyboardHost {
    var box: PretendBox
    init(_ box: PretendBox) { self.box = box }

    var textDocumentProxy: any UITextDocumentProxy { box }
    var hasFullAccess = true
    var isKeyboardInWindow: Bool { true }
    func attachInputModeSwitch(to button: UIButton) {}
}

/// A text box with the cursor at the end of `before`.
@MainActor final class PretendBox: NSObject, UITextDocumentProxy {
    var before = ""
    var after = ""
    /// As many apps do: of the text around the cursor only its line is shown, with the return that it begins with.
    var showsOneLine = false
    /// Some show nothing at all after a return.
    var showsNothingAfterReturn = false
    /// Others show only so many letters.
    var showsAtMost = Int.max
    /// As Safari does with a long text: it goes on saying that the box is empty, until the cursor moves.
    var sticksWhenEmptied = false
    private var isStuck = false
    var documentContextBeforeInput: String? {
        if isStuck { return nil }
        if showsNothingAfterReturn, before.last == "\n" { return "" }
        let line = showsOneLine ? before.lastIndex(of: "\n").map { before[$0...] } : nil
        return String((line ?? before[...]).suffix(showsAtMost))
    }
    var documentContextAfterInput: String? {
        let line = showsOneLine ? after.prefix { $0 != "\n" } : after[...]
        return line.isEmpty ? nil : String(line.prefix(showsAtMost))
    }
    var selectedText: String? {
        get { picked.map { cutsSelection ? Self.cut($0) : $0 } }
        set { picked = newValue }
    }
    private var picked: String?
    private static func cut(_ text: String) -> String {
        let sentences = text.components(separatedBy: ". ")
        return sentences.count < 3 ? text : sentences[0] + ".   " + sentences.last!
    }
    /// Of a long one iOS tells only the first and the last sentence.
    var cutsSelection = false
    var documentInputMode: UITextInputMode? { nil }
    var documentIdentifier = UUID()
    var hasText: Bool { !isStuck && !(before + after).isEmpty }
    var isSecureTextEntry = false
    var keyboardType = UIKeyboardType.default
    var textContentType: UITextContentType! = nil
    var autocapitalizationType = UITextAutocapitalizationType.sentences

    func insertText(_ text: String) {
        selectedText = nil // what is typed takes its place
        before += text
    }
    private(set) var deletes = 0
    func deleteBackward() {
        deletes += 1
        if selectedText?.isEmpty == false { return selectedText = nil }
        let gone = TypingRules.deleted(by: 1, from: before) // letters like ಮಾ in two steps
        before = String(before.unicodeScalars.dropLast(gone.unicodeScalars.count))
        if before.isEmpty, sticksWhenEmptied { isStuck = true }
    }
    func adjustTextPosition(byCharacterOffset offset: Int) {
        moves += 1
        if let picked, offset != 0 { // from its end
            before += picked
            self.picked = nil
        }
        if offset != 0 { isStuck = false }
        let all = Array((before + after).utf16), place = min(max(before.utf16.count + offset, 0), all.count)
        before = String(decoding: all[..<place], as: UTF16.self)
        after = String(decoding: all[place...], as: UTF16.self)
    }
    private(set) var moves = 0
    func setMarkedText(_ markedText: String, selectedRange: NSRange) {}
    func unmarkText() {}
}
