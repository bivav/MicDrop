import Foundation

/// How likely each letter is after the previous one: a letter-pair model of English plus romanized
/// Nepali/Hindi (`shared/data/letter-pairs.json`, made by `tools/keymodel/generate.py`).
public enum LetterModel {
    /// ln P(`next` | `previous`). `next` is a lowercase letter or a digit; `previous` nil, a space, punctuation
    /// or non-Latin text means a word start. Anything else gets a low floor.
    public static func logProbability(of next: Character, after previous: Character?) -> Double {
        let prev = previous.flatMap { Character($0.lowercased()) }
        if next.isASCII, next.isNumber {
            // Digits: likely after a digit, rare mid-word.
            if let prev, prev.isASCII, prev.isNumber { return log(0.5) }
            if let prev, letterIndex(prev) != nil { return log(0.002) }
            return log(0.03)
        }
        guard let n = letterIndex(next) else { return log(0.001) }
        let context = prev.flatMap(letterIndex).map { $0 + 1 } ?? 0
        return table[context][n]
    }

    private static func letterIndex(_ c: Character) -> Int? {
        guard let a = c.asciiValue, a >= 97, a <= 122 else { return nil }
        return Int(a) - 97
    }

    /// Add-one smoothed log probabilities, one row per context.
    private static let table: [[Double]] = LetterPairs.counts.map { row in
        let total = Double(row.reduce(0, +)) + Double(row.count)
        return row.map { log((Double($0) + 1) / total) }
    }
}
