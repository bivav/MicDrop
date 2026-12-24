import Foundation

/// The cursor in the app's text field, as a keyboard sees it: a sentence or two on each side, nothing more.
@MainActor public protocol FieldCursor {
    var before: String? { get }
    var after: String? { get }
    /// Moves by UTF-16 units and waits for the app to catch up. False when nothing changed: the end of the text,
    /// or an app that doesn't let keyboards move the cursor.
    func move(by offset: Int) async -> Bool
}

/// The message "Fix typos" works on: the whole text, however it got there (typed, dictated, pasted, or written with
/// another keyboard).
public enum MessageToFix {
    /// About how much of a long text is taken: this much up to its end, starting at most `maxAhead` past the cursor.
    public static let maxLength = 2000
    public static let maxAhead = 1000
    /// Stands in for a picture or other attachment. Never deleted: it couldn't be put back.
    private static let attachment: Character = "\u{FFFC}"

    public static func isWorthFixing(_ text: String) -> Bool { text.contains(where: \.isLetter) }

    /// Reads the whole message by stepping the cursor to its end, back to its start, and to its end again, where it
    /// stays. Every step is checked against what is shown there. Nil when that doesn't add up.
    @MainActor public static func read(_ field: some FieldCursor) async -> String? {
        var passed = 0
        while passed < maxAhead {
            let shown = field.after ?? ""
            let part = shown.prefix { $0 != attachment }
            if part.isEmpty, !shown.isEmpty { break }
            // Nothing is shown past a line break, so step over it to see what follows.
            guard await field.move(by: part.isEmpty ? 1 : part.utf16.count) else { break }
            let before = field.before ?? ""
            if part.isEmpty {
                if before.last == attachment { _ = await field.move(by: -1); break }
            } else if !(before.hasSuffix(part) || (!before.isEmpty && part.hasSuffix(before))) {
                return nil
            }
            passed += max(1, part.count)
            if part.count < shown.count { break }
        }
        let end = (field.before ?? "", field.after ?? "")

        var text = ""
        while text.count < maxLength {
            let shown = field.before ?? ""
            let part = visiblePart(shown)
            if part.isEmpty { break }
            guard await field.move(by: -part.utf16.count) else { return nil }
            let after = field.after ?? ""
            guard after.isEmpty ? part.first?.isNewline == true : after.hasPrefix(part) || part.hasPrefix(after)
            else { return nil }
            text = part + text
            if part.count < shown.count { break }
        }
        guard !text.isEmpty else { return "" }
        guard await field.move(by: text.utf16.count), (field.before ?? "", field.after ?? "") == end else { return nil }
        return text
    }

    /// What can be fixed without moving the cursor: the text shown before it, after any attachment.
    public static func visiblePart(_ before: String) -> String {
        String(before.reversed().prefix { $0 != attachment }.reversed())
    }

    /// Changes `old`, which ends at the cursor, into `new` while touching as little as possible: what comes before
    /// the first difference stays, so mentions and formatting there survive.
    public static func edit(from old: String, to new: String) -> (deleteCount: Int, insert: String) {
        let count = zip(old, new).prefix { $0 == $1 }.count // whole characters, so never half an emoji
        return (TypingRules.deleteBackwardCount(for: String(old.dropFirst(count))), String(new.dropFirst(count)))
    }
}
