import Foundation

/// Names and words that dictations get wrong, spelled as the user wants them, the newest first. They go to OpenAI with every
/// dictation: to the speech model, which then listens for them, and to the one that writes. The wording is in `shared/data/prompts`.
public enum SpokenNames {
    /// OpenAI doesn't say how many it takes, or how long.
    public static let most = 100, longest = 60

    /// `names` with what was typed or pasted. A comma or a new line starts another name. One that is there already takes the new
    /// spelling. A full list stays as it is.
    public static func adding(_ typed: String, to names: [String]) -> [String] {
        var all = names, new: [String] = []
        for name in clean(split(typed)) {
            if let place = all.firstIndex(where: { isSame($0, name) }) { all[place] = name } else { new.append(name) }
        }
        return Array(new.prefix(max(0, most - all.count))) + all
    }

    /// `names` with what was typed in the place of `old`. Nothing typed changes nothing. One that is there already is there once.
    public static func changing(_ old: String, to typed: String, in names: [String]) -> [String] {
        let new = clean(split(typed))
        guard let place = names.firstIndex(of: old), !new.isEmpty else { return names }
        func others(_ some: ArraySlice<String>) -> [String] { some.filter { name in !new.contains { isSame($0, name) } } }
        let before = others(names[..<place]), after = others(names[(place + 1)...])
        return before + new.prefix(max(1, most - before.count - after.count)) + after
    }

    /// What the keyboard can suggest of `names`. Of a longer one ("Pashupatinath Temple") that is each word English doesn't have.
    public static func typed(_ names: [String], notIn list: SwipeWords) -> [String] {
        var seen: Set<String> = []
        return names.flatMap { name -> [String] in
            let parts = name.split(whereSeparator: \.isWhitespace)
            let words = parts.compactMap { Words.word(in: $0).map(Words.plain) }
            return parts.count < 2 ? words : words.filter { $0.count > 1 && list.commonness(of: $0.lowercased()) == nil }
        }.filter { seen.insert($0.lowercased()).inserted }
    }

    /// What was typed and isn't in `names`, because there was no room. It stays in the field.
    public static func left(of typed: String, in names: [String]) -> String {
        split(typed).compactMap { clean([$0]).first }.filter { name in !names.contains { isSame($0, name) } }.joined(separator: ", ")
    }

    private static func split(_ typed: String) -> [String] { typed.split { $0 == "," || $0.isNewline }.map(String.init) }

    /// Once each, and only what may be sent: OpenAI refuses the whole request over a <, a > or a line break in a name.
    public static func clean(_ names: [String]) -> [String] {
        var all: [String] = []
        for name in names {
            let name = String(name.filter { $0 != "<" && $0 != ">" }.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(longest))
            if !name.isEmpty, !all.contains(where: { isSame($0, name) }) { all.append(name) }
            if all.count == most { break }
        }
        return all
    }

    public static func isSame(_ one: String, _ other: String) -> Bool { one.compare(other, options: .caseInsensitive) == .orderedSame }

    /// A prompt for writing a dictation, with the names.
    public static func told(_ prompt: String, _ names: [String]) -> String {
        rule(names).map { prompt + (prompt.hasSuffix("\n") ? "\n" : "\n\n") + $0 + "\n" } ?? prompt
    }

    /// What to do with the names. Nil without any.
    public static func rule(_ names: [String]) -> String? {
        let names = clean(names)
        return names.isEmpty ? nil : Prompts.names.replacingOccurrences(of: "{names}", with: names.joined(separator: ", "))
    }
}
