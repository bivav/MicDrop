import Foundation

/// English words that were heard in Nepali letters. The AI only says how those are spelled ("रिडिजाइन = redesign"), and each has to
/// sound like what was heard. So a word is never replaced by another one that means the same.
enum HeardEnglish {
    /// Whether there is a word that the rules don't know.
    static func isIn(_ text: String) -> Bool { words(in: text).contains { !Nepali.knows($0) } }

    /// The text with the English words of `answer` in it, one on each line. What isn't good is left out.
    static func write(_ answer: String, into text: String) -> String {
        var spelled: [String: String] = [:]
        for line in answer.split(whereSeparator: \.isNewline) {
            guard let sign = line.firstIndex(of: "=") else { continue }
            let heard = words(in: String(line[..<sign]))
            let english = line[line.index(after: sign)...].trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'`“”‘’.,"))
            let parts = heard.count == 1 ? [english] : english.split(separator: " ").map(String.init)
            guard parts.count == heard.count else { continue }
            for (word, part) in zip(heard, parts) where !Nepali.knows(word) && isSame(part, as: word) { spelled[word] = part }
        }
        return pieces(of: text).map { spelled[$0.text] ?? $0.text }.joined().precomposedStringWithCanonicalMapping
    }

    private static func words(in text: String) -> [String] { pieces(of: text).filter(\.isWord).map(\.text) }

    /// Runs of Devanagari letters, and what is between them.
    private static func pieces(of text: String) -> [(text: String, isWord: Bool)] {
        var pieces: [(text: String, isWord: Bool)] = []
        for scalar in text.decomposedStringWithCanonicalMapping.unicodeScalars where scalar.value != 0x200C && scalar.value != 0x200D {
            let isWord = (0x0900...0x0963).contains(scalar.value) || (0x0970...0x097F).contains(scalar.value)
            if pieces.last?.isWord != isWord { pieces.append(("", isWord)) }
            pieces[pieces.count - 1].text.unicodeScalars.append(scalar)
        }
        return pieces
    }

    /// In English letters, no more than an ending longer, and with the same sound: see `isAlike`.
    private static func isSame(_ english: String, as heard: String) -> Bool {
        let parts = english.split(separator: " ")
        guard (1...3).contains(parts.count), english.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || " -'".contains($0)) }) else { return false }
        // "enough", but "high". And व is what both "v" and "w" are written with
        let written = ["f", ""].map { spoken(english, gh: $0) }
        let said = [heard, heard.replacingOccurrences(of: "व", with: "भ"), heard.replacingOccurrences(of: "व", with: "य")].map(Nepali.spell)
        return written.contains { one in said.contains { isAlike(one, $0) } }
    }

    /// They begin with the same sound, and at most one consonant in three differs. Without any consonant, their first letter counts.
    private static func isAlike(_ english: String, _ heard: String) -> Bool {
        let a = sounds(english), b = sounds(heard)
        guard let first = a.first, first == b.first else {
            func start(_ word: String) -> Character? { word.first.map { "hwy".contains($0) ? $0 : "a" } }
            return a.isEmpty && b.isEmpty && start(english) == start(heard)
        }
        return distance(a, b) <= (max(a.count, b.count) - 1) / 2
    }

    /// An English word without the letters that nobody says: "talk", "could", "knife".
    private static func spoken(_ word: String, gh: String) -> String {
        silent.reduce(word.lowercased()) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) }
            .replacingOccurrences(of: "\\Bgh", with: gh, options: .regularExpression)
    }
    private static let silent = [
        ("\\bkn", "n"), ("\\bps", "s"), ("\\bwho", "ho"), ("mb\\b", "m"), ("ng\\b", "n"), ("tch", "ch"), ("dge", "j"), ("edu", "eju"),
        ("[ts]ion", "shn"), ("ould", "ud"), ("alk", "ak"), ("al([fm])\\b", "a$1")]

    /// Consonants that are written for the same sound are one: "c" and "k", "d" and "t". Vowels, "h", "w" and "y" are left out.
    private static func sounds(_ word: String) -> [Int] {
        var result: [Int] = [], last = -1
        for letter in word {
            let sound = groups.firstIndex { $0.contains(letter) } ?? -1
            if sound >= 0, sound != last { result.append(sound) }
            last = sound
        }
        return result
    }
    private static let groups = ["bfpv", "cgjkqsxz", "dt", "l", "m", "n", "r"]

    private static func distance(_ a: [Int], _ b: [Int]) -> Int {
        var row = Array(0...b.count)
        for (i, one) in a.enumerated() {
            var before = row[0]
            row[0] = i + 1
            for (j, other) in b.enumerated() {
                let changed = before + (one == other ? 0 : 1)
                before = row[j + 1]
                row[j + 1] = min(changed, before + 1, row[j] + 1)
            }
        }
        return row[b.count]
    }
}
