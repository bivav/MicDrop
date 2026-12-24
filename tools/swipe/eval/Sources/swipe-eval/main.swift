import DictationCore
import Foundation

// swipe-eval WORDS.bin RECORDINGS.jsonl... [--tune] [--tune-half] [--context] [--learn N] [--set KNOB=X,...] [--misses N] [--word a,b]
//            [--nepali FILE] [--language N] [--sloppiness X]
//
// Replays recorded swipes and prints how often the right word came first and in the top three. Recording sessions are
// split in two: --tune only ever sees the "tune" half; judge by the "unseen" half.

struct Recording: Decodable {
    struct Point: Decodable { let t: Double; let x, y: Float }
    let session, word: String
    let canvas_width, canvas_height: Float
    let data: [Point]
    let distance: Float?
    let sentence: String?
    let word_idx: Int?
}

struct Sample: Sendable {
    let target: String
    let previous: String?
    let isKnown, isTuning: Bool
    let path: [SIMD2<Float>]
    let times: [Double]
    let sentence: String
    let before: String
    let rowHeight: Float
}

func parallel<T: Sendable>(_ n: Int, _ body: @Sendable (Int) -> T?) -> [T?] {
    let out = UnsafeMutableBufferPointer<T?>.allocate(capacity: n)
    out.initialize(repeating: nil)
    defer { out.deinitialize(); out.deallocate() }
    nonisolated(unsafe) let cells = out
    DispatchQueue.concurrentPerform(iterations: n) { cells[$0] = body($0) }
    return Array(out)
}

func letters(_ s: String) -> String { s.filter { $0 != "'" } }

/// The same half on every run (Swift's own hashes change).
func half(_ session: String) -> Bool { session.utf8.reduce(UInt32(5381)) { $0 &* 33 &+ UInt32($1) } >> 8 & 1 == 0 }

func load(_ file: String, known: Set<String>) -> [Sample] {
    let data = try! Data(contentsOf: URL(fileURLWithPath: file), options: .alwaysMapped)
    let lines = data.split(separator: 10)
    enum Row: Sendable { case ok(Sample), flagged, short, notWord, broken }
    let rows = parallel(lines.count) { i -> Row? in
        guard let r = try? JSONDecoder().decode(Recording.self, from: Data(lines[i])) else { return .broken }
        let word = r.word.lowercased().replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        guard word.count > 1, word.utf8.allSatisfy({ 97...122 ~= $0 || $0 == 39 }) else { return .notWord }
        if let d = r.distance, d >= 100_000 { return .flagged }
        let rowHeight = (r.canvas_height / 3) / (r.canvas_width / 10)
        let path = r.data.map { SIMD2($0.x * 10, $0.y * 3 * rowHeight) }
        // Shorter than a key: the keyboard takes it as a tap.
        guard let first = path.first, path.contains(where: { (($0 - first) * ($0 - first)).sum() >= 1 }) else { return .short }
        let sentence = (r.sentence ?? "").split(separator: " "), place = r.word_idx ?? 0
        let previous = 1...max(1, sentence.count) ~= place
            ? TypingContext(before: sentence.prefix(place).joined(separator: " ") + " ").previous : nil
        return .ok(Sample(target: word, previous: previous, isKnown: known.contains(word), isTuning: half(r.session), path: path, times: r.data.map { $0.t / 1000 }, sentence: r.sentence ?? "",
                          before: sentence.prefix(place).joined(separator: " ") + " ", rowHeight: rowHeight))
    }
    var samples: [Sample] = []
    var left = ["marked bad": 0, "shorter than a key": 0, "not a plain word": 0, "unreadable": 0]
    for row in rows {
        switch row {
        case .ok(let s): samples.append(s)
        case .flagged: left["marked bad"]! += 1
        case .short: left["shorter than a key"]! += 1
        case .notWord: left["not a plain word"]! += 1
        case .broken, nil: left["unreadable"]! += 1
        }
    }
    print("\(URL(fileURLWithPath: file).lastPathComponent): \(samples.count) swipes; left out: "
        + left.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", "))
    return samples
}

func hasDouble(_ s: String) -> Bool { zip(s, s.dropFirst()).contains { $0 == $1 } }

struct Score: Sendable { var n = 0, first = 0, three = 0, missing = 0, milliseconds: [Double] = [] }

/// --nepali FILE: messages in romanized Nepali. Every other one is learned as if dictated; the rest are swiped.
nonisolated(unsafe) var own: OwnWords?
nonisolated(unsafe) var extras: [SwipeDecoder.ExtraWord] = []
nonisolated(unsafe) var languageWeight: Float = 3

/// Use the previous word and the learned ones, as the keyboard does.
nonisolated(unsafe) var usesContext = false
/// What a user who typed some of the recorded sentences has taught the keyboard.
nonisolated(unsafe) var learned = LearnedWords()

func guesses(_ s: Sample, _ words: SwipeWords, _ tuning: SwipeDecoder.Tuning) -> [SwipeDecoder.Guess] {
    SwipeDecoder(words: words, layout: .qwerty(rowHeight: s.rowHeight), tuning: tuning)
        .guesses(for: s.path, times: s.times, extras: extras, bonus: usesContext
            ? SwipeDecoder.familiarity(after: s.previous, learned: learned, own: own, lean: own?.lean(before: s.before) ?? 0,
                                       weight: languageWeight) : nil)
}

func isRight(_ guess: String, _ s: Sample) -> Bool {
    let g = guess.lowercased()
    return g == s.target || (!s.isKnown && letters(g) == letters(s.target)) // "dont" for "don't"
}

func run(_ samples: [Sample], _ words: SwipeWords, _ tuning: SwipeDecoder.Tuning) -> Score {
    let results = parallel(samples.count) { i -> (Int, Double)? in
        let start = ContinuousClock.now
        let found = guesses(samples[i], words, tuning)
        let time = (ContinuousClock.now - start) / .milliseconds(1)
        return (found.firstIndex { isRight($0.word, samples[i]) } ?? 99, time)
    }
    var score = Score()
    for (s, r) in zip(samples, results) {
        score.n += 1
        if r!.0 == 0 { score.first += 1 }
        if r!.0 < 3 { score.three += 1 }
        if !s.isKnown { score.missing += 1 }
        score.milliseconds.append(r!.1)
    }
    score.milliseconds.sort()
    return score
}

func report(_ name: String, _ s: Score) {
    guard s.n > 0 else { return }
    func pct(_ a: Int, _ b: Int) -> String { String(format: "%.1f%%", 100 * Double(a) / Double(b)) }
    let ms = s.milliseconds
    print("\(name): \(s.n) swipes, first \(pct(s.first, s.n)), top three \(pct(s.three, s.n)), "
        + "not in the word list \(pct(s.missing, s.n)), "
        + String(format: "%.2f ms typical, %.2f ms worst 5%%", ms[ms.count / 2], ms[ms.count * 95 / 100]))
}

setvbuf(stdout, nil, _IOLBF, 0)
var args = Array(CommandLine.arguments.dropFirst())
let tunes = args.contains("--tune")
/// --tune-half: leave the unseen half alone while trying things out.
let tuneHalfOnly = args.contains("--tune-half")
args.removeAll { $0 == "--tune-half" }
args.removeAll { $0 == "--tune" }
usesContext = args.contains("--context")
args.removeAll { $0 == "--context" }
/// --word hell,help (or "doubles"): the tuning half's swipes of those words, with their guesses.
var asked: Set<String> = []
if let i = args.firstIndex(of: "--word") { asked = Set(args[i + 1].split(separator: ",").map(String.init)); args.removeSubrange(i...(i + 1)) }
var tuning = SwipeDecoder.Tuning()
/// --learn 400: as if the user had typed that many of the recorded sentences before.
var learnCount = 0
if let i = args.firstIndex(of: "--learn") { learnCount = Int(args[i + 1])!; args.removeSubrange(i...(i + 1)) }
let knobs: [(String, WritableKeyPath<SwipeDecoder.Tuning, Float>)] = [
    ("slack", \.slack), ("path", \.path), ("miss", \.miss), ("start", \.start), ("end", \.end),
    ("length", \.length), ("commonness", \.commonness), ("away", \.away), ("double", \.double), ("linger", \.linger),
    ("hold", \.hold), ("holdTime", \.holdTime), ("holdRatio", \.holdRatio), ("holdRarer", \.holdRarer),
    ("doubleAtEnd", \.doubleAtEnd),
]
/// --set away=2,double=3: try other settings.
if let i = args.firstIndex(of: "--set") {
    for setting in args[i + 1].split(separator: ",") {
        let parts = setting.split(separator: "=")
        tuning[keyPath: knobs.first { $0.0 == parts[0] }!.1] = Float(parts[1])!
    }
    args.removeSubrange(i...(i + 1))
}
/// How far off the letters made-up swipes are, in key widths.
nonisolated(unsafe) var sloppiness: Float = 0.4
if let i = args.firstIndex(of: "--sloppiness") { sloppiness = Float(args[i + 1])!; args.removeSubrange(i...(i + 1)) }
/// --language 3: how much the language of the words before counts.
if let i = args.firstIndex(of: "--language") { languageWeight = Float(args[i + 1])!; args.removeSubrange(i...(i + 1)) }
let nepaliAt = args.firstIndex(of: "--nepali")
let nepaliFile = nepaliAt.map { try! String(contentsOfFile: args[$0 + 1], encoding: .utf8) } ?? ""
if let i = nepaliAt { args.removeSubrange(i...(i + 1)) }
struct Seed: RandomNumberGenerator { var x: UInt64 = 7; mutating func next() -> UInt64 { x = x &* 6364136223846793005 &+ 1442695040888963407; return x ^ x >> 33 } }
var seed = Seed()
var misses = 0
if let i = args.firstIndex(of: "--misses") { misses = Int(args[i + 1])!; args.removeSubrange(i...(i + 1)) }
/// --write FILE: every swipe with its guesses, for the Kotlin core to repeat (see tools/swipe/compare).
var guessesFile: String?
if let i = args.firstIndex(of: "--write") { guessesFile = args[i + 1]; args.removeSubrange(i...(i + 1)) }
guard args.count >= 2, let words = SwipeWords(contentsOf: URL(fileURLWithPath: args[0])) else {
    print("usage: swipe-eval WORDS.bin RECORDINGS.jsonl... [--tune] [--tune-half] [--context] [--learn N] [--misses N] [--word a,b]"); exit(1)
}
let known = Set(words.all().map { $0.lowercased() })
var sets = args.dropFirst().map { (name: URL(fileURLWithPath: $0).lastPathComponent, samples: load($0, known: known)) }
if learnCount > 0 {
    // Sentences are split in two by their text: one half is learned from, the other judged.
    let sentences = Set(sets.flatMap(\.samples).map(\.sentence).filter { !$0.isEmpty && half($0) }).sorted().shuffled(using: &seed)
    for sentence in sentences.prefix(learnCount) { learned.learn(sentence, isComplete: true) }
    print("learned from \(min(learnCount, sentences.count)) of \(sentences.count) sentences, \(learned.count) words")
    sets = sets.map { ($0.name, $0.samples.filter { !$0.sentence.isEmpty && !half($0.sentence) }) }
}

/// Nobody has recorded Nepali swipes, so these are made up: past the letters by `sloppiness` key widths. English words
/// swiped this way come out right about as often as recorded ones do.
func madeUp(_ word: String, in sentence: String, before: String, _ random: inout Seed) -> Sample? {
    let word = word.lowercased().trimmingCharacters(in: .punctuationCharacters)
    let layout = SwipeLayout.qwerty(rowHeight: 1.44)
    guard Set(word.filter { $0 != "'" }).count > 1, word.utf8.allSatisfy({ 97...122 ~= $0 || $0 == 39 }) else { return nil }
    func normal() -> Float { (0..<12).reduce(-6) { sum, _ in sum + Float.random(in: 0...1, using: &random) } }
    let corners = word.utf8.filter { $0 != 39 }.map { layout.centers[Int($0) - 97] + SIMD2(normal(), normal()) * sloppiness }
    var path: [SIMD2<Float>] = []
    for (a, b) in zip(corners, corners.dropFirst()) {
        for step in 0...10 { path.append(a + (b - a) * (Float(step) / 10)) }
    }
    return Sample(target: word, previous: TypingContext(before: before).previous, isKnown: known.contains(word), isTuning: half(sentence),
                  path: path, times: path.indices.map { Double($0) * 0.012 }, sentence: sentence, before: before, rowHeight: 1.44)
}
if nepaliAt != nil {
    let messages = nepaliFile.split(separator: "\n").map(String.init)
    for _ in 0..<2 { for (i, message) in messages.enumerated() where i % 2 == 0 { learned.learn(message, isComplete: true, isDictated: true) } }
    let swipeable = Set(learned.swipeWords.map { $0.text.lowercased() })
    var made: [Sample] = [], unlearned = 0
    for (i, message) in messages.enumerated() where i % 2 == 1 {
        let words = message.split(separator: " ")
        for (j, word) in words.enumerated() {
            for _ in 0..<10 {
                guard let s = madeUp(String(word), in: message, before: words.prefix(j).map { $0 + " " }.joined(), &seed) else { continue }
                if !s.isKnown, !swipeable.contains(s.target) { unlearned += 1; continue }
                made.append(s)
            }
        }
    }
    print("Nepali: \(messages.count) messages, half learned; left out \(unlearned / 10) words neither learned nor English")
    let english = sets.flatMap(\.samples).filter { !$0.isTuning && $0.isKnown }.shuffled(using: &seed).prefix(4000)
        .compactMap { madeUp($0.target, in: $0.sentence, before: $0.before, &seed) }
    sets.append(("made-up English", english))
    sets.append(("made-up Nepali", made))
    sets.append(("  of those, words English lacks", made.filter { !$0.isKnown }))
}
if usesContext {
    extras = learned.swipeWords
    if languageWeight > 0 { own = OwnWords(learned, notIn: words) }
}

if let guessesFile {
    struct Line: Encodable { let path: [[Float]]; let times: [Double]; let rowHeight: Float; let before: String?; let words: [String]; let costs: [Float] }
    let samples = sets.flatMap(\.samples), settings = tuning
    let lines = parallel(samples.count) { i -> Data? in
        let s = samples[i], found = guesses(s, words, settings)
        return try! JSONEncoder().encode(Line(path: s.path.map { [$0.x, $0.y] }, times: s.times, rowHeight: s.rowHeight,
                                              before: usesContext ? s.before : nil, words: found.map(\.word), costs: found.map(\.cost))) + Data([10])
    }
    FileManager.default.createFile(atPath: guessesFile, contents: nil)
    let file = FileHandle(forWritingAtPath: guessesFile)!
    for line in lines { file.write(line!) }
    print("wrote \(samples.count) swipes with their guesses")
    exit(0)
}

if tunes {
    let sample = sets.flatMap { Array($0.samples.filter(\.isTuning).shuffled().prefix(6000)) }
    /// First guesses count most; the bar catches the rest.
    func value(_ t: SwipeDecoder.Tuning) -> Double {
        let s = run(sample, words, t)
        return (Double(s.first) + 0.5 * Double(s.three)) / Double(s.n)
    }
    var best = value(tuning)
    print(String(format: "tuning on %d swipes: %.4f", sample.count, best))
    var step: Float = 1.5
    for _ in 0..<5 {
        var improved = false
        for (name, knob) in knobs {
            for factor in [step, 1 / step] {
                while true {
                    var t = tuning
                    t[keyPath: knob] *= factor
                    let v = value(t)
                    guard v > best + 0.0002 else { break }
                    (tuning, best, improved) = (t, v, true)
                    print(String(format: "  %@ %.3f -> %.4f", name, t[keyPath: knob], v))
                }
            }
        }
        for change in [(1, 0), (-1, 0), (0, 2), (0, -1)] {
            var t = tuning
            t.endKeys += change.0
            t.band += change.1
            guard t.endKeys > 1, t.band > 0 else { continue }
            let v = value(t)
            if v > best + 0.0005 { (tuning, best, improved) = (t, v, true); print("  endKeys \(t.endKeys) band \(t.band) -> \(v)") }
        }
        if !improved { step = 1 + (step - 1) / 2 }
    }
    print(tuning)
}

for set in sets {
    report("\(set.name) tune half", run(set.samples.filter(\.isTuning), words, tuning))
    if !tuneHalfOnly { report("\(set.name) UNSEEN half", run(set.samples.filter { !$0.isTuning }, words, tuning)) }
    let doubles = set.samples.filter { hasDouble($0.target) }
    report("\(set.name) double letters, tune half", run(doubles.filter(\.isTuning), words, tuning))
    if !tuneHalfOnly { report("\(set.name) double letters, UNSEEN half", run(doubles.filter { !$0.isTuning }, words, tuning)) }
}
for s in sets.flatMap(\.samples) where s.isTuning && (asked.contains(s.target) || asked.contains("doubles") && hasDouble(s.target)) {
    print(s.previous ?? "-", s.target, "->", guesses(s, words, tuning).map { "\($0.word) \(String(format: "%.1f", $0.cost))" }.joined(separator: ", "))
}
if misses > 0 {
    // From the tuning half only, so the unseen half stays unseen.
    for s in sets.flatMap({ $0.samples.filter(\.isTuning) }).shuffled() where misses > 0 {
        let found = guesses(s, words, tuning)
        if let first = found.first, isRight(first.word, s) { continue }
        print(s.target + (s.isKnown ? "" : " (not in list)"), "->", found.map { "\($0.word) \(String(format: "%.1f", $0.cost))" }.joined(separator: ", "))
        misses -= 1
    }
}
