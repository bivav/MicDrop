import DictationCore
import Foundation

/// The names it should spell right (`SpokenNames`), in a file that can be edited by hand too: one on each line. Lines that start
/// with # are notes, and stay where they are.
struct NamesFile: Sendable {
    let url: URL

    var names: [String] { ((try? lines()) ?? []).names }

    /// What was typed on the card. New ones go before the others, below the notes at the top.
    /// Answers with those that there is no room for.
    @discardableResult func add(_ typed: String) throws -> String {
        var lines = try lines()
        // A name can't start like a note
        let typed = typed.split { $0 == "," || $0.isNewline }.map { $0.drop { $0 == "#" || $0.isWhitespace } }.joined(separator: "\n")
        let old = lines.names, all = SpokenNames.adding(typed, to: old)
        let left = SpokenNames.left(of: typed, in: all)
        guard all != old else { return left }
        var new: [String] = []
        for name in all where !old.contains(name) {
            if let place = lines.firstIndex(where: { $0.isName(name) }) { lines[place] = name } else { new.append(name) }
        }
        lines.insert(contentsOf: new, at: lines.firstIndex { $0.name != nil } ?? lines.endIndex)
        try write(lines)
        return left
    }

    func delete(_ name: String) throws {
        let lines = try lines()
        try write(lines.filter { !$0.isName(name) })
    }

    /// None when there is no file yet. One that can't be read isn't written over.
    private func lines() throws -> [String] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        var lines = try String(contentsOf: url, encoding: .utf8).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        while lines.last?.isBlank == true { lines.removeLast() }
        return lines
    }

    private func write(_ lines: [String]) throws {
        try Data((lines + [""]).joined(separator: "\n").utf8).write(to: url, options: .atomic)
    }
}

private extension String {
    /// The name on this line. Nil on an empty one and in a note.
    var name: String? { trimmingCharacters(in: .whitespaces).hasPrefix("#") ? nil : SpokenNames.clean([self]).first }
    func isName(_ other: String) -> Bool { name.map { SpokenNames.isSame($0, other) } ?? false }
}

private extension [String] {
    var names: [String] { SpokenNames.clean(compactMap(\.name)) }
}
