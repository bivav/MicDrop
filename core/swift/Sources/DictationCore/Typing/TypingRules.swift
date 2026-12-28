import Foundation

public enum ShiftState: Sendable {
    case off, once, locked
}

public enum TypingRules {
    /// Characters after which dictated text should not get a leading space.
    private static let noSpaceAfter: Set<Character> = ["(", "\"", "\u{201C}", "'", "[", "{", "/", "-"]

    /// Smallest context tail that still counts as "our text" when the host truncates `documentContextBeforeInput`.
    public static let minTruncatedMatch = 20

    /// Characters to delete to replace `inserted` (the last dictation) in place, or nil when the field no longer
    /// matches or a selection exists (deleteBackward would delete the selection instead). The text counts as
    /// unchanged when the context ends with `inserted`, or when the host truncated the context and what it
    /// returned (at least `minTruncatedMatch` characters) is a tail of `inserted`.
    public static func restyleReplacement(before: String?, inserted: String, selected: String?) -> Int? {
        guard !inserted.isEmpty, let before, !before.isEmpty, selected?.isEmpty ?? true else { return nil }
        if before.hasSuffix(inserted) { return deleteBackwardCount(for: inserted) }
        if inserted.hasSuffix(before), before.count >= minTruncatedMatch { return deleteBackwardCount(for: inserted) }
        return nil
    }

    /// The text that replaces `inserted` (the last dictation, as typed into the field) with `text` in another style.
    /// When the context still contains all of `inserted`, spacing is recomputed against what precedes it. When the
    /// host truncated the context (so what precedes it is unknown), `inserted`'s own leading whitespace is kept,
    /// since the `restyleReplacement` delete count removes that whitespace too.
    public static func restyleReplacementText(_ text: String, inserted: String, before: String?) -> String {
        let before = before ?? ""
        if before.hasSuffix(inserted) {
            let prefix = String(before.dropLast(inserted.count))
            return textToInsert(dictated: text, before: prefix.isEmpty ? nil : prefix)
        }
        return String(inserted.prefix(while: { $0.isWhitespace })) + text
    }

    /// The whole message with the last dictation in it (`inserted`) changed to `text`. The cursor was right after it, with `before`
    /// and `after` shown around it. The message stays as it was if the dictation isn't in it, or if it could be in two places.
    public static func message(_ message: String, changing inserted: String, to text: String, before: String, after: String) -> String {
        guard !inserted.isEmpty else { return message }
        var ends = (Array(message.indices) + [message.endIndex]).filter { end in
            let said = message[..<end]
            return said.hasSuffix(inserted) && (said.hasSuffix(before) || before.hasSuffix(said)) && message[end...].hasPrefix(after)
        }
        // Nothing is shown past a line break
        if ends.count > 1, after.isEmpty { ends.removeAll { message[$0...].first?.isNewline == false } }
        guard ends.count == 1, let end = ends.first else { return message }
        let lead = String(message[..<end].dropLast(inserted.count))
        return lead + textToInsert(dictated: text, before: lead.isEmpty ? nil : lead) + message[end...]
    }

    /// How many `deleteBackward()` calls remove `text` in a UITextDocumentProxy. This is NOT `String.count`:
    /// emoji graphemes go in one call and everything else one grapheme per call, but Indic graphemes are
    /// deliberately counted one per Unicode scalar, since the proxy deletes conjuncts and vowel signs piecemeal.
    public static func deleteBackwardCount(for text: String) -> Int {
        text.reduce(0) { total, grapheme in
            let scalars = grapheme.unicodeScalars
            if isEmojiGrapheme(scalars) { return total + 1 }
            if scalars.contains(where: { (0x0900...0x0DFF).contains($0.value) }) { return total + scalars.count }
            return total + 1
        }
    }

    /// What so many `deleteBackward()` calls take from the end of `before`: the other way round of `deleteBackwardCount`.
    public static func deleted(by count: Int, from before: String) -> String {
        var rest = before, left = count
        while left > 0, let last = rest.last {
            let needed = deleteBackwardCount(for: String(last))
            if needed <= left { rest.removeLast() } else { rest.unicodeScalars.removeLast(left) }
            left -= needed
        }
        return String(String.UnicodeScalarView(before.unicodeScalars.dropFirst(rest.unicodeScalars.count)))
    }

    private static func isEmojiGrapheme(_ scalars: String.UnicodeScalarView) -> Bool {
        scalars.contains { s in
            let v = s.value
            return s.properties.isEmojiPresentation || v == 0xFE0F || v == 0x200D || v == 0x20E3
                || (0x1F1E6...0x1F1FF).contains(v) || (0x1F3FB...0x1F3FF).contains(v)
        }
    }

    /// Prepends a space when inserting after a word; skips it at field start,
    /// after whitespace, or after an opening/separator character.
    public static func textToInsert(dictated: String, before: String?) -> String {
        guard !dictated.isEmpty, let last = before?.last else { return dictated }
        if last.isWhitespace || last.isNewline || noSpaceAfter.contains(last) || hasNoSpaces(last) || hasNoSpaces(dictated[dictated.startIndex]) {
            return dictated
        }
        return " " + dictated
    }

    /// Japanese and Chinese letters and their full stops: no spaces are written around them.
    private static func hasNoSpaces(_ letter: Character) -> Bool {
        letter.unicodeScalars.first.map { (0x3000...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) || (0xFF00...0xFFEF).contains($0.value) } ?? false
    }

    /// True at field start or after a sentence terminator followed by a space, or after a newline.
    public static func shouldAutoCapitalize(before: String?) -> Bool {
        guard let before, !before.isEmpty else { return true }
        if before.last(where: { $0 != " " })?.isNewline == true { return true }
        return before.hasSuffix(". ") || before.hasSuffix("! ") || before.hasSuffix("? ")
    }

    /// True when the text ends with a single space preceded by a letter or digit,
    /// so a double-space gesture can replace it with ". ".
    public static func doubleSpaceReplacement(before: String?) -> Bool {
        guard let before, before.count >= 2, before.hasSuffix(" ") else { return false }
        guard let prev = before.dropLast().last else { return false }
        return prev.isLetter || prev.isNumber
    }

    /// Characters to delete for "delete word": trailing whitespace, then the run of non-whitespace before it.
    public static func wordDeletionCount(before: String?) -> Int {
        guard let before else { return 0 }
        let word = before.reversed().drop(while: \.isWhitespace)
        return before.count - word.drop { !$0.isWhitespace }.count
    }

    /// Shift transition on a tap; a double-tap locks shift regardless of current state.
    public static func nextShift(after tap: ShiftState, doubleTap: Bool) -> ShiftState {
        if doubleTap { return .locked }
        switch tap {
        case .off: return .once
        case .once: return .off
        case .locked: return .off
        }
    }

    /// Shift state for the next character: held down, shift always gives capitals, also when pressing it just turned
    /// off the capital a sentence starts with.
    public static func shiftBeforeCharacter(_ s: ShiftState, shiftHeld: Bool) -> ShiftState {
        shiftHeld && s == .off ? .once : s
    }

    /// Shift state after a character is typed: a one-shot shift clears, a lock persists.
    /// While the shift key is physically held, shift stays as it is, so every letter typed is uppercase.
    public static func shiftAfterCharacter(_ s: ShiftState, shiftHeld: Bool = false) -> ShiftState {
        if shiftHeld { return s }
        return s == .once ? .off : s
    }

    /// Shift state when a held shift key is released: if letters were typed during the hold, the hold was
    /// used as a modifier, so shift turns off (a lock stays); otherwise it was a plain tap and is unchanged.
    /// `letterPressed`: a finger is still on a letter pressed during the hold, which gets its capital when it lifts.
    public static func shiftAfterHoldRelease(_ s: ShiftState, typedDuringHold: Bool,
                                             letterPressed: Bool = false) -> ShiftState {
        if s == .locked { return s }
        if letterPressed { return .once }
        return typedDuringHold ? .off : s
    }
}
