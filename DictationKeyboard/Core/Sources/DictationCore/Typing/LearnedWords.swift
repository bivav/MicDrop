import Foundation

/// Words and word pairs the user has typed, with how often. Kept on the phone only (see `LearnedWordsStore`).
public struct LearnedWords: Codable, Equatable, Sendable {
    public static let maxWords = 3000
    public static let maxPairs = 6000
    /// Uses before a word iOS doesn't know is suggested, so a one-off typo never is.
    public static let minUsesWhenUnknown = 2

    struct Entry: Codable, Equatable, Sendable {
        /// As the user writes it (Bivav, iPhone, thik).
        var text: String
        var uses: Int
        /// The message it was last used in: the oldest go first when the list is full.
        var last: Int
    }

    /// Lowercased word → entry.
    private(set) var words: [String: Entry] = [:]
    /// "previous next", lowercased → entry (`text` is the next word).
    private(set) var pairs: [String: Entry] = [:]
    private var messages = 0

    public init() {}

    public var count: Int { words.count }

    /// Learns from a finished message (or part of one). `isComplete` is false when it may stop mid-word.
    public mutating func learn(_ message: String, isComplete: Bool) {
        messages += 1
        for line in message.split(whereSeparator: \.isNewline) {
            var tokens = line.split(whereSeparator: \.isWhitespace)
            if !isComplete, line.endIndex == message.endIndex, line.last?.isLetter == true { tokens.removeLast() }
            var previous: String?
            for token in tokens {
                guard let word = Words.word(in: token), word.count <= 30 else { previous = nil; continue }
                let text = Words.plain(word), key = text.lowercased()
                Self.note(key, text: display(text, key: key, startsSentence: previous == nil), in: &words, at: messages)
                if let previous { Self.note("\(previous) \(key)", text: key, in: &pairs, at: messages) }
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

    private static func note(_ key: String, text: String, in entries: inout [String: Entry], at message: Int) {
        entries[key] = Entry(text: text, uses: (entries[key]?.uses ?? 0) + 1, last: message)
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
    public func learn(_ message: String, isComplete: Bool) throws -> LearnedWords {
        var learned = try load()
        learned.learn(message, isComplete: isComplete)
        try JSONEncoder().encode(learned).write(to: url, options: [.atomic, .completeFileProtection])
        return learned
    }

    public func clear() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }
}
