import Foundation

/// Words and word pairs the user has typed or dictated, with how often. Kept on the phone only (see `LearnedWordsStore`).
public struct LearnedWords: Codable, Equatable, Sendable {
    public static let maxWords = 3000
    public static let maxPairs = 6000
    /// Uses before a word iOS doesn't know is suggested, so a one-off typo never is.
    public static let minUsesWhenUnknown = 2

    struct Entry: Codable, Equatable, Sendable {
        /// As the user writes it (Bivav, iPhone, thik).
        var text: String
        var uses: Int
        /// How many of those were dictated: someone else's spelling, and maybe misheard.
        var heard: Int?
        /// The message it was last used in: the oldest go first when the list is full.
        var last: Int

        var typed: Int { uses - (heard ?? 0) }
    }

    /// Lowercased word → entry.
    private(set) var words: [String: Entry] = [:]
    /// "previous next", lowercased → entry (`text` is the next word).
    private(set) var pairs: [String: Entry] = [:]
    private var messages = 0

    public init() {}

    public var count: Int { words.count }

    /// Learns from a finished message (or part of one). `isComplete` is false when it may stop mid-word.
    /// A dictated message counts each word once, so what was misheard twice in it still isn't trusted.
    public mutating func learn(_ message: String, isComplete: Bool, isDictated: Bool = false) {
        messages += 1
        var seen: Set<String> = []
        for line in message.split(whereSeparator: \.isNewline) {
            var tokens = line.split(whereSeparator: \.isWhitespace)
            if !isComplete, line.endIndex == message.endIndex, line.last?.isLetter == true { tokens.removeLast() }
            var previous: String?
            for token in tokens {
                guard let word = Words.word(in: token), word.count <= 30 else { previous = nil; continue }
                let text = Words.plain(word), key = text.lowercased()
                // Dictation can also write Devanagari, which these keys can't.
                if isDictated, !key.utf8.allSatisfy({ 97...122 ~= $0 || $0 == 0x27 }) { previous = nil; continue }
                if !isDictated || seen.insert(key).inserted {
                    note(key, text: display(text, key: key, startsSentence: previous == nil), in: \.words, isDictated)
                }
                if let previous, !isDictated || seen.insert("\(previous) \(key)").inserted {
                    note("\(previous) \(key)", text: key, in: \.pairs, isDictated)
                }
                previous = Words.endsSentence(token) ? nil : key
            }
        }
        Self.trim(&words, to: Self.maxWords)
        Self.trim(&pairs, to: Self.maxPairs)
    }

    /// A sentence's first word is capitalized for the sentence, not for itself.
    private func display(_ text: String, key: String, startsSentence: Bool) -> String {
        guard startsSentence, text.dropFirst() == key.dropFirst() else { return text }
        return words[key]?.text ?? key
    }

    private mutating func note(_ key: String, text: String, in entries: WritableKeyPath<Self, [String: Entry]>, _ isDictated: Bool) {
        let old = self[keyPath: entries][key]
        // Typed capitals win over dictated ones.
        self[keyPath: entries][key] = Entry(text: isDictated && old.map { $0.typed > 0 } ?? false ? old!.text : text,
                                            uses: (old?.uses ?? 0) + 1,
                                            heard: isDictated ? (old?.heard ?? 0) + 1 : old?.heard, last: messages)
    }

    /// Without words only dictation writes that way: once the user types "cha", dictation's "chha" is gone. The two
    /// are one swipe, and would be offered side by side.
    public func inTheUsersSpelling() -> LearnedWords {
        guard words.values.contains(where: { $0.heard != nil }) else { return self }
        /// The keys it takes, a double letter being one.
        func path(_ word: String) -> [UInt8] {
            word.utf8.reduce(into: []) { if $1 != 0x27, $1 != $0.last { $0.append($1) } }
        }
        let typed = Set(words.filter { $0.value.typed >= Self.minUsesWhenUnknown }.map { path($0.key) })
        let others = Set(words.filter { $0.value.typed == 0 && CommonWords.rank[$0.key] == nil && typed.contains(path($0.key)) }.keys)
        guard !others.isEmpty else { return self }
        var result = self
        result.words = words.filter { !others.contains($0.key) }
        result.pairs = pairs.filter { !$0.key.split(separator: " ").contains { others.contains(String($0)) } }
        return result
    }

    /// Drops the least used (then oldest) down to 90% of `limit`, so it doesn't run on every message.
    private static func trim(_ entries: inout [String: Entry], to limit: Int) {
        guard entries.count > limit else { return }
        let keep = entries.sorted { ($0.value.uses, $0.value.last) > ($1.value.uses, $1.value.last) }.prefix(limit * 9 / 10)
        entries = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
    }

    // MARK: - Lookup (lowercased words)

    func uses(of word: String) -> Int { words[word]?.uses ?? 0 }
    func uses(of word: String, after previous: String?) -> Int { previous.flatMap { pairs["\($0) \(word)"]?.uses } ?? 0 }
    func text(for word: String) -> String? { words[word]?.text }

    /// Words that go on from `prefix`, used often enough to trust.
    func completions(of prefix: String) -> [String] {
        words.filter { $0.value.uses >= Self.minUsesWhenUnknown && $0.key.count > prefix.count && $0.key.hasPrefix(prefix) }
            .map(\.key)
    }

    /// Words typed after `previous`, most used first.
    func next(after previous: String) -> [String] {
        let prefix = "\(previous) "
        return pairs.filter { $0.key.hasPrefix(prefix) }
            .sorted { ($0.value.uses, $0.value.last) > ($1.value.uses, $1.value.last) }
            .map(\.value.text)
    }
}

/// `LearnedWords` in the App Group, readable only while the phone is unlocked.
public struct LearnedWordsStore: Sendable {
    private let url: URL

    public init(directory: URL) { url = directory.appendingPathComponent("learned-words.json") }

    /// Nil when the App Group is unavailable (no Full Access).
    public static func shared() -> LearnedWordsStore? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppSettings.appGroupID)
            .map(LearnedWordsStore.init(directory:))
    }

    /// Empty when nothing is stored; throws when the file is there but can't be read now (the phone is locked).
    public func load() throws -> LearnedWords {
        guard FileManager.default.fileExists(atPath: url.path) else { return LearnedWords() }
        let data = try Data(contentsOf: url)
        return (try? JSONDecoder().decode(LearnedWords.self, from: data)) ?? LearnedWords()
    }

    /// Adds a message to what is on disk now, so words cleared in the app stay cleared.
    public func learn(_ message: String, isComplete: Bool, isDictated: Bool = false) throws -> LearnedWords {
        var learned = try load()
        learned.learn(message, isComplete: isComplete, isDictated: isDictated)
        try JSONEncoder().encode(learned).write(to: url, options: [.atomic, .completeFileProtection])
        return learned
    }

    public func clear() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }
}
