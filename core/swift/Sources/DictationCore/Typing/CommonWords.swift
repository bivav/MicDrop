import Foundation

/// Everyday chat English, written by hand for this app: which words are common, and what tends to follow what.
/// It only has to be good enough to start with; what the user types soon counts for more. The words are in `shared/data`.
enum CommonWords {
    /// Lowercased word → place in the list, 0 the most common.
    static let rank: [String: Int] = {
        var rank: [String: Int] = [:]
        for word in CommonWordsData.words.split(whereSeparator: \.isWhitespace).map(String.init) where rank[word] == nil { rank[word] = rank.count }
        return rank
    }()

    static let following: [String: [String]] = {
        var following: [String: [String]] = [:]
        for line in CommonWordsData.pairs.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            for next in parts[1].split(separator: " ").map(String.init) where following[key]?.contains(next) != true {
                following[key, default: []].append(next)
            }
        }
        return following
    }()

    /// dont → don't, for every word above with an apostrophe.
    static let contractions: [String: String] = Dictionary(
        rank.keys.filter { $0.contains("'") }.map { ($0.replacingOccurrences(of: "'", with: ""), $0) }, uniquingKeysWith: { a, _ in a })
    /// Without the apostrophe these are everyday words too, so the contraction is only a second guess.
    static let ambiguousContractions = Set(CommonWordsData.ambiguousContractions)

    /// What to offer at the start of a sentence, and after a word nothing is known about.
    static let starters = CommonWordsData.starters
    static let anywhere = CommonWordsData.anywhere

    /// 1 for the most common word down to 0 for one not in the list.
    static func commonness(_ word: String) -> Double {
        rank[word].map { 1 - 0.8 * Double($0) / Double(rank.count) } ?? 0
    }

    /// Always written this way.
    static func written(_ word: String) -> String {
        if word == "i" || word.hasPrefix("i'") { return "I" + word.dropFirst() }
        return properNames[word] ?? word
    }
    private static let properNames: [String: String] = Dictionary(uniqueKeysWithValues:
        CommonWordsData.names.map { ($0.lowercased(), $0) })
}
