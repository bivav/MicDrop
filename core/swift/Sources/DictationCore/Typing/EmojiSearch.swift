import Foundation

/// Finds emoji by what people call them, from their Unicode names, English country names and
/// `shared/data/emoji-keywords.txt`.
///
/// The index is a sorted word list, so a query costs a binary search per word. It takes a moment to build and is
/// some 350 KB: the keyboard makes one when search opens and drops it when search closes.
public struct EmojiSearch: Sendable {
    public static let maxResults = 60

    /// One emoji a word leads to. `isMain`: the word is what this emoji is called ("cat" for 🐱) rather than one
    /// word among others in its name ("cat" for 😻, "smiling cat face with heart-shaped eyes").
    private struct Match {
        var emoji: UInt16
        /// Position in its keyword row, where the best emoji comes first. Names count as second place, so the
        /// row decides what leads.
        var place: UInt8
        var isMain: Bool
    }

    /// Every known emoji, in catalogue order.
    private let emoji: [String]
    /// `plain` form → position in `emoji`.
    private let positions: [String: Int]
    /// Sorted; `words[i]` leads to `matches[starts[i]..<starts[i + 1]]`.
    private let words: [String]
    private let starts: [Int]
    private let matches: [Match]

    public init() {
        emoji = EmojiCategory.allCases.flatMap(\.emoji)
        var positions: [String: Int] = [:]
        positions.reserveCapacity(emoji.count)
        var families: [String: [Int]] = [:]
        var index: [String: [Match]] = [:]

        func add(_ term: [String], for position: Int, place: Int) {
            let telling = term.filter { !Self.generic.contains($0) && !Self.fillers.contains($0) }
            for word in term where term.count == 1 || !Self.fillers.contains(word) {
                let isMain = term.count == 1 || telling == [word]
                index[word, default: []].append(Match(emoji: UInt16(position), place: UInt8(min(place, 100)), isMain: isMain))
            }
        }

        for (i, e) in emoji.enumerated() {
            positions[Self.plain(e)] = i
            families[Self.family(e), default: []].append(i)
            add(Self.name(of: e), for: i, place: 1)
        }
        for row in EmojiData.keywords.split(separator: "\n") {
            let parts = row.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let terms = parts[0].split(separator: ",").map { Self.words(in: String($0)) }
            for (place, e) in parts[1].split(separator: " ").enumerated() {
                for position in families[Self.family(String(e))] ?? [] {
                    for term in terms { add(term, for: position, place: place) }
                }
            }
        }

        let sorted = index.sorted { $0.key < $1.key }
        self.positions = positions
        words = sorted.map(\.key)
        matches = sorted.flatMap(\.value)
        starts = sorted.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1.value.count) }
    }

    // MARK: - Searching

    /// Emoji (without skin tones) for which every word of `query` begins one of their words, best first. Recently
    /// used ones win between equals. With nothing to search for: `recents` as they are, or common emoji.
    public func results(for query: String, recents: [String] = []) -> [String] {
        let typed = Self.words(in: query)
        guard let last = typed.last else { return Self.suggestions(recents: recents) }
        let telling = typed.filter { !Self.fillers.contains($0) }
        let found = find(telling.isEmpty ? typed : telling, recents: recents)
        // "statue o" on the way to "statue of liberty".
        if found.isEmpty, telling.count > 1, Self.fillers.contains(where: { $0.hasPrefix(last) }) {
            return find(telling.dropLast(), recents: recents)
        }
        return found
    }

    /// Shown before anything is typed; needs no index.
    public static func suggestions(recents: [String]) -> [String] {
        let known = recents.filter(EmojiCategory.isKnown)
        return known.isEmpty ? common.filter(EmojiCategory.isKnown) : known
    }

    private static let noMatch = Int.max

    private func find(_ query: [String], recents: [String]) -> [String] {
        var costs = [Int](repeating: 0, count: emoji.count)
        for word in query.prefix(8) {
            let own = wordCosts(word)
            for i in costs.indices {
                costs[i] = costs[i] == Self.noMatch || own[i] == Self.noMatch ? Self.noMatch : costs[i] + own[i]
            }
        }
        var recency: [Int: Int] = [:]
        for (i, e) in recents.enumerated() {
            if let position = positions[Self.plain(e)], recency[position] == nil { recency[position] = i }
        }
        // Kind of match, then recently used, then place in the keyword row, then catalogue order.
        return costs.indices.filter { costs[$0] != Self.noMatch }
            .map { i in
                (kind: costs[i] / Self.kindStep, recency: recency[i] ?? .max, place: costs[i] % Self.kindStep, position: i)
            }
            .sorted { ($0.kind, $0.recency, $0.place, $0.position) < ($1.kind, $1.recency, $1.place, $1.position) }
            .prefix(Self.maxResults)
            .map { emoji[$0.position] }
    }

    /// More than eight words' places can add up to.
    private static let kindStep = 1000

    /// How well one word of the query fits each emoji: whole word before a beginning, then main before incidental.
    private func wordCosts(_ query: String) -> [Int] {
        var costs = [Int](repeating: Self.noMatch, count: emoji.count)
        func add(_ word: Int, isWhole: Bool) {
            for match in matches[starts[word]..<starts[word + 1]] {
                let kind = (isWhole ? 0 : 2) + (match.isMain ? 0 : 1)
                costs[Int(match.emoji)] = min(costs[Int(match.emoji)], kind * Self.kindStep + Int(match.place))
            }
        }
        var i = firstWord(notBefore: query)
        while i < words.count, words[i].hasPrefix(query) {
            add(i, isWhole: words[i] == query)
            i += 1
        }
        // "dragons" also means "dragon".
        if query.count > 3, query.hasSuffix("s"), !query.hasSuffix("ss") {
            let singular = String(query.dropLast())
            let i = firstWord(notBefore: singular)
            if i < words.count, words[i] == singular { add(i, isWhole: true) }
        }
        return costs
    }

    private func firstWord(notBefore word: String) -> Int {
        var low = 0, high = words.count
        while low < high {
            let middle = (low + high) / 2
            if words[middle] < word { low = middle + 1 } else { high = middle }
        }
        return low
    }

    // MARK: - Words

    /// Lowercased and without accents; "man's" is one word, "heart-shaped" two.
    static func words(in text: String) -> [String] {
        var text = text.lowercased()
        if !text.utf8.allSatisfy({ $0 < 0x80 }) {
            text = text.folding(options: .diacriticInsensitive, locale: nil)
        }
        text.removeAll { $0 == "'" || $0 == "’" }
        return text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Left out of names and queries, unless there is nothing else: "cup of tea" is about a cup and tea.
    private static let fillers: Set<String> = ["a", "an", "and", "for", "i", "in", "is", "my", "of", "on", "so", "the", "to", "with", "you"]
    /// Can be searched for, but don't make a name any longer: "cat face" is still the main cat.
    private static let generic: Set<String> = ["face", "flag", "sign", "squared", "symbol"]

    /// What to call the parts whose Unicode name isn't what people say.
    private static let partNames: [UInt32: [String]] = [
        0x1F9D1: ["person"], 0x1F468: ["man"], 0x1F469: ["woman"],
        0x2640: ["woman", "female"], 0x2642: ["man", "male"],
        0x1F9B0: ["red", "hair", "ginger"], 0x1F9B1: ["curly", "hair"], 0x1F9B2: ["bald"], 0x1F9B3: ["white", "hair"],
        0x200D: [], 0xFE0F: [], 0x20E3: [],
    ]
    private static let britishFlags = ["gbeng": "England", "gbsct": "Scotland", "gbwls": "Wales"]
    private static let english = Locale(identifier: "en_US")

    /// The words of an emoji's name; for one joined from several (🧑‍🍳), of all its parts.
    private static func name(of emoji: String) -> [String] {
        let scalars = emoji.unicodeScalars
        // Flags: two regional indicators spell a country code; Britain's nations are spelled in tag characters.
        let letters = scalars.compactMap { 0x1F1E6...0x1F1FF ~= $0.value ? Unicode.Scalar($0.value - 0x1F1E6 + 65) : nil }
        if letters.count == 2 {
            let code = String(String.UnicodeScalarView(letters))
            return words(in: english.localizedString(forRegionCode: code) ?? code) + ["flag"]
        }
        let tags = scalars.compactMap { 0xE0061...0xE007A ~= $0.value ? Unicode.Scalar($0.value - 0xE0000) : nil }
        if !tags.isEmpty {
            return words(in: britishFlags[String(String.UnicodeScalarView(tags))] ?? "") + ["flag"]
        }
        let isGendered = scalars.contains { $0.value == 0x2640 || $0.value == 0x2642 }
        var name: [String] = []
        for scalar in scalars {
            var part = partNames[scalar.value] ?? words(in: scalar.properties.name ?? "")
            // Old symbols are "black" or "white" for filled or outlined: ❤️ is "heavy black heart".
            if scalar.value < 0x10000 || part.last == "index" { part.removeAll { ["black", "white", "heavy"].contains($0) } }
            // 👳‍♀️ is "man with turban" and a female sign.
            if isGendered, scalar.value > 0x10000 { part.removeAll { $0 == "man" || $0 == "woman" } }
            for word in part where !name.contains(word) { name.append(word) }
        }
        return name
    }

    /// Without skin tones and emoji-style selectors, which vary between ways of writing the same emoji.
    private static func plain(_ emoji: String) -> String {
        String(String.UnicodeScalarView(emoji.unicodeScalars.filter { $0.value != 0xFE0F && !(0x1F3FB...0x1F3FF ~= $0.value) }))
    }

    /// The same for the versions of one emoji: any gender, facing either way.
    private static func family(_ emoji: String) -> String {
        var scalars = Array(plain(emoji).unicodeScalars)
        while scalars.count > 2, [0x2640, 0x2642, 0x27A1].contains(scalars[scalars.count - 1].value) { scalars.removeLast(2) }
        // A person and what they work with or look like.
        if scalars.count == 3, [0x1F468, 0x1F469].contains(scalars[0].value), scalars[1].value == 0x200D {
            scalars[0] = "\u{1F9D1}"
        }
        return String(String.UnicodeScalarView(scalars))
    }

    private static let common = [
        "😂", "❤️", "🤣", "👍", "😭", "🙏", "😘", "🥰", "😍", "😊", "🎉", "😁", "💕", "🥺", "😅", "🔥", "☺️", "🤦", "🤷", "🙄",
        "😆", "🤗", "😉", "🎂", "🤔", "👏", "🙂", "😳", "🥳", "😎", "👌", "💜", "😔", "💪", "✨", "👀", "😴", "🙈", "💯", "👋",
    ]
}
