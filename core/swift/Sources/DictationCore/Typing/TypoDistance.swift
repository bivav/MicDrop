import Foundation

/// How likely a finger was to turn one word into another: about 0.5 for a neighbouring key, 1 or more for a
/// slip that doesn't happen by accident.
enum TypoDistance {
    private static let rows: [[Character]] = [Array("qwertyuiop"), Array("asdfghjkl"), Array("zxcvbnm")]
    private static let position: [Character: (x: Double, y: Double)] = {
        var p: [Character: (x: Double, y: Double)] = [:]
        for (y, row) in rows.enumerated() {
            for (x, c) in row.enumerated() { p[c] = (Double(x) + [0, 0.5, 1.5][y], Double(y)) }
        }
        return p
    }()

    static func areNeighbours(_ a: Character, _ b: Character) -> Bool {
        guard a != b, let a = position[a], let b = position[b] else { return false }
        return abs(a.x - b.x) <= 1 && abs(a.y - b.y) <= 1
    }

    /// Both lowercased. Infinity past `limit`.
    static func between(_ typed: String, _ meant: String, limit: Double = 3) -> Double {
        let a = Array(typed), b = Array(meant)
        guard !a.isEmpty, !b.isEmpty, Double(abs(a.count - b.count)) * 0.4 <= limit else { return .infinity }
        var older: [Double] = []
        var previous = [0.0]
        for c in b { previous.append(previous.last! + missing(c, after: nil)) }
        for i in 1...a.count {
            var row = [previous[0] + 0.8]
            for j in 1...b.count {
                let x = a[i - 1], y = b[j - 1]
                var best = previous[j - 1] + (x == y ? 0 : (areNeighbours(x, y) ? 0.5 : 1.1) + (i == 1 && j == 1 ? 0.3 : 0))
                best = min(best, row[j - 1] + missing(y, after: j > 1 ? b[j - 2] : nil)) // left out
                best = min(best, previous[j] + (i > 1 && a[i - 2] == x ? 0.4 : 0.8)) // typed twice, or by accident
                if i > 1, j > 1, x == b[j - 2], a[i - 2] == y, x != y { best = min(best, older[j - 2] + 0.4) } // swapped
                row.append(best)
            }
            if row.min()! > limit { return .infinity }
            older = previous
            previous = row
        }
        return previous[b.count] > limit ? .infinity : previous[b.count]
    }

    private static func missing(_ c: Character, after previous: Character?) -> Double {
        c == "'" ? 0.05 : c == previous ? 0.4 : 0.8
    }
}
