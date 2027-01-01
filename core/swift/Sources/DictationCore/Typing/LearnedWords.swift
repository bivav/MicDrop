import Foundation

/// Words and word pairs the user has typed or dictated, with how often. Kept on the phone only (see `LearnedWordsStore`).
public struct LearnedWords: Codable, Equatable, Sendable {
    public static let maxWords = 3000
    public static let maxPairs = 6000
    private static let maxLength = 30
    /// Uses before a word iOS doesn't know is suggested, so a one-off typo never is.
    public static let minUsesWhenUnknown = 2

    struct Entry: Codable, Equatable, Sendable {
        /// As the user mostly writes it (Asha, iPhone, thik).
        var text: String
        var uses: Int
        /// How many of those were dictated: someone else's spelling, and maybe misheard.
        var heard: Int?
        /// The message it was last used in: the oldest go first when the list is full.
        var last: Int
        /// How often it was written without capitals, and with which ones. Not counted: a sentence's first capital.
        /// Nil for words learned before these were counted, when `text` was just the latest one.
        var plain: Int?
        var capitals: [String: Int]?
        /// The user wrote `text` in the Dictionary: no other spelling takes its place.
        var isCorrected: Bool?

        var typed: Int { uses - (heard ?? 0) }
        var capitalUses: Int { capitals?.values.reduce(0, +) ?? 0 }

        /// Both as one.
        func joined(_ other: Entry?) -> Entry {
            guard let other else { return self }
            var entry = self
            entry.uses += other.uses
            entry.heard = heard == nil && other.heard == nil ? nil : (heard ?? 0) + (other.heard ?? 0)
            entry.last = max(last, other.last)
            return entry
        }

        func knowing(_ list: SwipeWords, key: String) -> Entry {
            if isCorrected == true { return self }
            let isClear = (text == key ? plain ?? 0 : capitalUses) >= 2
            if isClear, !text.isShouted { return self }
            guard let usual = list.written(key), !isClear || !usual.isShouted else { return self }
            var entry = self
            entry.text = usual
            return entry
        }
    }

    /// Lowercased word → entry.
    private(set) var words: [String: Entry] = [:]
    /// "previous next", lowercased → entry (`text` is the next word).
    private(set) var pairs: [String: Entry] = [:]
    private var messages = 0
    /// Lowercased words the user deleted: they aren't learned again. Nil in files from before that could be done.
    private var removed: Set<String>?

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
                guard let word = Words.word(in: token), word.count <= Self.maxLength else { previous = nil; continue }
                let text = Words.plain(word), key = text.lowercased()
                // Dictation can also write Devanagari, which these keys can't.
                if isDictated, !key.utf8.allSatisfy({ 97...122 ~= $0 || $0 == 0x27 }) { previous = nil; continue }
                if removed?.contains(key) == true { previous = nil; continue }
                if !isDictated || seen.insert(key).inserted {
                    noteSpelling(text, of: key, startsSentence: previous == nil, isDictated)
                }
                if let previous, !isDictated || seen.insert("\(previous) \(key)").inserted {
                    let pair = "\(previous) \(key)"
                    pairs[pair] = used(pairs[pair], text: key, isDictated)
                }
                previous = Words.endsSentence(token) ? nil : key
            }
        }
        Self.trim(&words, to: Self.maxWords)
        Self.trim(&pairs, to: Self.maxPairs)
    }

    private func used(_ old: Entry?, text: String, _ isDictated: Bool) -> Entry {
        Entry(text: old?.text ?? text, uses: (old?.uses ?? 0) + 1,
              heard: isDictated ? (old?.heard ?? 0) + 1 : old?.heard, last: messages,
              plain: old?.plain, capitals: old?.capitals, isCorrected: old?.isCorrected)
    }

    /// Counts how the word was written: one "Birthday" must not outweigh many a "birthday".
    private mutating func noteSpelling(_ text: String, of key: String, startsSentence: Bool, _ isDictated: Bool) {
        let old = words[key]
        var entry = used(old, text: key, isDictated)
        defer { words[key] = entry }
        if entry.isCorrected == true { return }
        if let old, old.plain == nil {
            entry.plain = old.text == key ? 1 : 0
            entry.capitals = old.text == key ? nil : [old.text: 1]
        }
        entry.plain = entry.plain ?? 0
        // Typed capitals win over dictated ones.
        if isDictated, let old, old.typed > 0 { return }
        // A sentence's first word is capitalized for the sentence, not for itself.
        if startsSentence, text != key, text.dropFirst() == key.dropFirst() { return }
        if !isDictated, let old, old.typed == 0 { (entry.plain, entry.capitals) = (0, nil) }
        if text == key { entry.plain! += 1 } else { entry.capitals = (entry.capitals ?? [:]).merging([text: 1], uniquingKeysWith: +) }
        // As often with a capital as without: it can do without. KTM and Ktm as often: the quieter one.
        let capitals = entry.capitals?.max { ($0.value, $1.key.isShouted ? 1 : 0, $0.key) < ($1.value, $0.key.isShouted ? 1 : 0, $1.key) }
        entry.text = capitals.map { entry.capitalUses > entry.plain! ? $0.key : key } ?? key
    }

    /// These words with the usual spelling of those in `list`, unless the user clearly has their own: written that way
    /// twice, and not just shouted.
    public func knowing(_ list: SwipeWords) -> LearnedWords {
        var result = self
        result.words = Dictionary(uniqueKeysWithValues: words.map { ($0.key, $0.value.knowing(list, key: $0.key)) })
        return result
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

    // MARK: - In the Dictionary

    /// The words the keyboard only knows from the user, the most used first. Not those in `mine`, which are shown on their own, and
    /// not English ones: the keyboard would still know them without this.
    public func shown(notIn list: SwipeWords, besides mine: [String] = []) -> [String] {
        let mine = Set(mine.map { Words.plain($0).lowercased() })
        return inTheUsersSpelling().words.filter { key, entry in
            entry.uses >= Self.minUsesWhenUnknown && !mine.contains(key) && list.commonness(of: key) == nil
                && CommonWords.rank[key] == nil && CommonWords.contractions[key] == nil
        }
        .sorted { ($0.value.uses, $0.value.last, $1.key) > ($1.value.uses, $1.value.last, $0.key) }
        .map(\.value.text)
    }

    /// Forgets a word, and doesn't learn it again.
    public mutating func remove(_ word: String) {
        let key = Words.plain(word).lowercased()
        words[key] = nil
        pairs = pairs.filter { !$0.key.split(separator: " ").contains { $0 == key } }
        removed = (removed ?? []).union([key])
    }

    /// What is `typed` as a word that can be learned. Nil when it is anything else, or more than one.
    public static func word(_ typed: String) -> String? {
        let parts = typed.split(whereSeparator: \.isWhitespace)
        guard parts.count == 1, let word = Words.word(in: parts[0]), word.count <= maxLength else { return nil }
        return Words.plain(word)
    }

    /// Writes a word the way it is `typed`, for good. What is known about the old spelling goes to the new one, and the old one isn't
    /// learned again. Everyday words get no capitals: "Will" must not change every "will".
    public mutating func correct(_ word: String, to typed: String) {
        let old = Words.plain(word).lowercased()
        guard let text = Self.word(typed), let entry = words[old] else { return }
        let new = text.lowercased()
        if new != old {
            words[old] = nil
            pairs = pairs.reduce(into: [:]) { all, pair in
                let key = pair.key.split(separator: " ").map { $0 == old ? new : String($0) }
                var entry = pair.value
                if let next = key.last { entry.text = next }
                let joined = key.joined(separator: " ")
                all[joined] = entry.joined(all[joined])
            }
            removed = (removed ?? []).union([old]).subtracting([new])
        }
        var corrected = entry.joined(new == old ? nil : words[new])
        // The user wrote it, whoever was heard saying it before.
        corrected.heard = nil
        if CommonWords.rank[new] == nil {
            (corrected.text, corrected.isCorrected) = (text, true)
        } else {
            corrected.isCorrected = nil
            (corrected.text, corrected.plain, corrected.capitals) = (words[new]?.text ?? new, words[new]?.plain ?? corrected.uses, words[new]?.capitals)
        }
        words[new] = corrected
    }

    /// Lets the words of `names` be learned again: the user wrote them into their own.
    public mutating func allow(_ names: [String]) {
        guard let old = removed else { return }
        let left = old.subtracting(names.flatMap { $0.split(whereSeparator: \.isWhitespace).map { Words.plain($0).lowercased() } })
        removed = left.isEmpty ? nil : left
    }

    /// These words, written the way they are in `mine`. Not everyday ones: the name "Will" must not change every "will".
    public func spelled(as mine: [String]) -> LearnedWords {
        var result = self
        for word in mine where CommonWords.rank[word.lowercased()] == nil { result.words[word.lowercased()]?.text = word }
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

private extension String {
    /// All capitals.
    var isShouted: Bool { count > 1 && self == uppercased() }
}

/// `LearnedWords` in the App Group, readable only while the phone is unlocked.
public struct LearnedWordsStore: Sendable {
    private let url: URL
    /// Only tests change this: a Mac with a locked screen can't write protected files either.
    var writing: Data.WritingOptions = [.atomic, .completeFileProtection]

    public init(directory: URL) { url = directory.appendingPathComponent("learned-words.json") }

    /// Nil when the App Group is unavailable (no Full Access).
    public static func shared() -> LearnedWordsStore? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppSettings.appGroupID)
            .map(LearnedWordsStore.init(directory:))
    }

    /// Empty when nothing is stored; throws when the file is there but can't be read now (the phone is locked). A damaged one is set
    /// aside.
    public func load() throws -> LearnedWords {
        guard FileManager.default.fileExists(atPath: url.path) else { return LearnedWords() }
        let data = try Data(contentsOf: url)
        if let words = try? JSONDecoder().decode(LearnedWords.self, from: data) { return words }
        try DamagedFile.setAside(url)
        return LearnedWords()
    }

    /// Adds a message to what is on disk now, so words cleared in the app stay cleared.
    public func learn(_ message: String, isComplete: Bool, isDictated: Bool = false) throws -> LearnedWords {
        try change { $0.learn(message, isComplete: isComplete, isDictated: isDictated) }
    }

    /// Changes what is on disk now. Nothing is written when that is the same after it. The keyboard and the app are two programs: when
    /// the other one wrote meanwhile, `change` is made again, to what it wrote.
    public func change(_ change: (inout LearnedWords) -> Void) throws -> LearnedWords {
        for isLast in [false, false, false, true] {
            let version = version, old = try load()
            var learned = old
            change(&learned)
            guard learned != old else { return old }
            let data = try JSONEncoder().encode(learned)
            guard version == self.version || isLast else { continue }
            try data.write(to: url, options: writing)
            return learned
        }
        return try load()
    }

    /// Every write makes a new file.
    private var version: [String]? {
        guard let about = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return [about[.systemFileNumber], about[.modificationDate]].map { String(describing: $0) }
    }

    public func clear() throws {
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        try DamagedFile.delete(of: url)
    }
}
