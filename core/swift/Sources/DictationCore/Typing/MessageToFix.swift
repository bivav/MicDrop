import Foundation

/// The cursor in the app's text field, as a keyboard sees it: a sentence or two on each side, nothing more.
@MainActor public protocol FieldCursor {
    var before: String? { get }
    var after: String? { get }
    /// Moves by UTF-16 units and waits for the app to catch up. False when nothing changed: the end of the text,
    /// or an app that doesn't let keyboards move the cursor.
    func move(by offset: Int) async -> Bool
    /// Until the app has surely answered, however busy it is.
    func wait() async
}

public extension FieldCursor {
    func wait() async {}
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

    /// What was read, with the cursor left at its end.
    public struct Reading: Equatable, Sendable {
        public let text: String
        /// How many letters of it came after the cursor, before it was moved.
        public let ahead: Int
        /// How far the cursor was moved, in the app's own count: this much back, and it is where it was.
        public let moved: Int
        /// False when there is more than was taken.
        public let isWhole: Bool

        public init(text: String, ahead: Int = 0, moved: Int = 0, isWhole: Bool = true) {
            self.text = text
            self.ahead = ahead
            self.moved = moved
            self.isWhole = isWhole
        }

        /// The text with `words` where the cursor was.
        public func with(_ words: String) -> String { text.dropLast(ahead) + words + text.suffix(ahead) }
    }

    @MainActor public static func read(_ field: some FieldCursor) async -> String? {
        await read(field, upTo: maxLength, ahead: maxAhead)?.text
    }

    /// Reads the whole message by stepping the cursor to its end, and from where it was to its start. It stays at the end.
    /// Every step is checked against what is shown there. Nil when that doesn't add up.
    @MainActor public static func read(_ field: some FieldCursor, upTo maxLength: Int, ahead maxAhead: Int) async -> Reading? {
        let walk = Walk(field), start = walk.shown
        var after = "", before = "", isAtEnd = false, isAtStart = false
        forwards: while after.count < maxAhead {
            switch await walk.forwards() {
            case .text(let more): after += more
            case .edge: isAtEnd = true; break forwards
            case .attachment: break forwards
            case .lost: return await walk.goHome()
            }
        }
        let end = walk.shown, moved = walk.moved
        guard await walk.go(to: 0), walk.shown == start else { return await walk.goHome() }
        backwards: while before.count + after.count < maxLength {
            switch await walk.backwards() {
            case .text(let more): before = more + before
            case .edge: isAtStart = true; break backwards
            case .attachment: break backwards
            case .lost: return await walk.goHome()
            }
        }
        guard await walk.go(to: moved), walk.shown == end else { return await walk.goHome() }
        return Reading(text: before + after, ahead: after.count, moved: moved, isWhole: isAtStart && isAtEnd)
    }

    /// Whether `selected` may be only a part. Of a long selection iOS tells the first and the last sentence, or the first and the last
    /// 250 letters, with a space between them, and doesn't say so.
    public static func mayBeCut(_ selected: String) -> Bool {
        let core = selected.trimmingCharacters(in: .whitespacesAndNewlines)
        return selected.count >= 200 || core.contains(where: \.isNewline) || core.range(of: #"[.!?…।]\s|\s\s"#, options: .regularExpression) != nil
    }

    /// All that is selected, of which the app shows `selected`, with `before` in front of it. Nothing is selected then: the cursor is
    /// at its end. Nil when it can't be found.
    @MainActor public static func readSelection(_ field: some FieldCursor, showing selected: String, after before: String, upTo maxLength: Int) async -> Reading? {
        // A move begins at the end of the selection
        guard await field.move(by: -1), await field.move(by: 1),
              let text = await read(field, upTo: maxLength, ahead: 0)?.text else { return nil }
        if text.hasSuffix(selected) { return Reading(text: selected) }
        let letters = Array(text), shown = Array(selected)
        let line = before.reversed().prefix { !$0.isNewline }, lead = before.isEmpty ? [] : line.isEmpty ? ["\n"] : Array(line.reversed())
        func isStart(_ place: Int) -> Bool {
            guard lead.isEmpty ? place == 0 || letters[place - 1].isNewline : letters[..<place].suffix(lead.count).elementsEqual(lead) else { return false }
            let first = zip(letters[place...], shown).prefix { $0 == $1 }.count
            let last = shown[first...].drop(while: \.isWhitespace)
            return first > 0 && !last.isEmpty && place + first + last.count <= letters.count && letters.suffix(last.count).elementsEqual(last)
        }
        let starts = letters.indices.filter(isStart)
        guard let start = lead.isEmpty && starts.first == 0 ? 0 : starts.count == 1 ? starts[0] : nil else { return nil }
        return Reading(text: String(letters[start...]))
    }

    /// Steps through a text box. What apps show of it, and how they count, differs:
    /// - An app's own box shows a sentence or two and counts 🙂 as two, a web page shows ten words and counts it as one.
    /// - Nothing is shown past a return. A web page shows some of what comes before it, with a space too many when it begins there.
    @MainActor private final class Walk<Field: FieldCursor> {
        enum Step { case text(String), edge, attachment, lost }
        private let field: Field
        /// From where it began, in the app's own count.
        private(set) var moved = 0
        /// Known after the first letter that shows it.
        private var countsLetters: Bool?
        /// Never over a return and other letters at once: some pages show two where the cursor finds one.
        private var isByLine = false

        init(_ field: Field) { self.field = field }

        var shown: [String] { [field.before ?? "", field.after ?? ""] }

        func go(to place: Int) async -> Bool { place == moved ? true : await move(place - moved) }

        func goHome() async -> Reading? {
            _ = await go(to: 0)
            return nil
        }

        private func move(_ offset: Int) async -> Bool {
            guard await field.move(by: offset) else { return false }
            moved += offset
            return true
        }

        func forwards() async -> Step {
            let shown = field.after ?? ""
            if shown.first == attachment { return .attachment }
            let line = String(shown.prefix { $0 != attachment && !$0.isNewline })
            if !line.isEmpty { return await pass(line, isBack: false) ? .text(line) : .lost }
            guard await move(1) else { return .edge }
            let passed = field.before?.last ?? "\n" // some show nothing after a return
            guard passed == attachment else { return .text(String(passed)) }
            return await move(-1) ? .attachment : .lost
        }

        func backwards() async -> Step {
            let shown = field.before ?? "", all = visiblePart(shown)
            if all.isEmpty {
                if !shown.isEmpty { return .attachment }
                guard await move(-1) else { return .edge }
                let passed = field.after?.first ?? "\n"
                guard passed == attachment else { return .text(String(passed)) }
                return await move(1) ? .attachment : .lost
            }
            let part = isByLine ? String(all.reversed().prefix { !$0.isNewline }.reversed()) : all
            // "\n Hi": the space may not be there, so it begins at "Hi". "\nHi" is right as it is
            let isSure = part.first?.isNewline == true && part.dropFirst().first?.isWhitespace == false
            let words = isSure ? part : String(part.drop(while: \.isWhitespace))
            if words.isEmpty { return await move(-1) ? .text(String(part.last ?? "\n")) : .lost }
            let place = moved
            if await pass(words, isBack: true) { return .text(words) }
            guard !isByLine, words.contains(where: \.isNewline), await go(to: place) else { return .lost }
            isByLine = true
            return await backwards()
        }

        /// Over all of `part`, which is next to the cursor. False when the cursor is somewhere else then.
        private func pass(_ part: String, isBack: Bool) async -> Bool {
            let way = isBack ? -1 : 1
            guard part.count != part.utf16.count, countsLetters == nil else {
                return await move(way * (countsLetters == true ? part.count : part.utf16.count)) && hasPassed(part, isBack: isBack)
            }
            let old = shown, place = moved
            if await move(way * part.utf16.count) {
                await field.wait()
                if shown == old { moved = place } // further than the end: nothing was done
                if moved != place, hasPassed(part, isBack: isBack) { countsLetters = false; return true }
                guard await go(to: place) else { return false }
            }
            guard await move(way * part.count) else { return false }
            await field.wait()
            countsLetters = true
            return hasPassed(part, isBack: isBack)
        }

        private func hasPassed(_ part: String, isBack: Bool) -> Bool {
            if isBack {
                let after = field.after ?? ""
                return after.isEmpty ? part.first?.isNewline == true : after.hasPrefix(part) || part.hasPrefix(after)
            }
            let before = field.before ?? ""
            return !before.isEmpty && (before.hasSuffix(part) || part.hasSuffix(before))
        }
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
