import CoreGraphics
import Foundation
import Testing
@testable import DictationCore

/// Runs `shared/examples`, which the Kotlin core runs too: the same input must give the same result in both.
/// `tools/examples/record.py` fills in the results of new cases.
struct SharedExamplesTests {
    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../../shared/examples").standardizedFileURL
    static let files = ["typing", "language", "touch", "words", "swipe", "emoji", "openai", "clipboard"]

    @Test func everyFileIsRun() throws {
        let found = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path).filter { $0.hasSuffix(".json") }
        #expect(Set(found) == Set(Self.files.map { "\($0).json" }))
    }

    @Test(arguments: files) func examples(file: String) throws {
        let data = try Data(contentsOf: Self.folder.appending(path: "\(file).json"))
        let document = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let cases = try #require(document["cases"] as? [[String: Any]])
        #expect(!cases.isEmpty)
        var results: [[String: Any]] = []
        for example in cases {
            let call = try #require(example["call"] as? String), input = Input(try #require(example["in"] as? [String: Any]))
            let out = try #require(try Self.run(call, input), "unknown call \(call)")
            let differs = !Self.same(out, example["out"])
            results.append(["out": out, "differs": differs])
            if ProcessInfo.processInfo.environment["EXAMPLES_OUT"] == nil {
                #expect(!differs, "\(call) \(input.values)\n  expected \(example["out"] ?? "nothing")\n  got \(out)")
            }
        }
        if let path = ProcessInfo.processInfo.environment["EXAMPLES_OUT"] { try Self.record(results, file: file, path: path) }
    }

    /// What a call gets, read by name.
    struct Input {
        let values: [String: Any]
        init(_ values: [String: Any]) { self.values = values }
        func text(_ name: String) -> String { optionalText(name) ?? "" }
        func optionalText(_ name: String) -> String? { values[name] as? String }
        func number(_ name: String) -> Double { optionalNumber(name) ?? 0 }
        func optionalNumber(_ name: String) -> Double? { (values[name] as? NSNumber)?.doubleValue }
        func bool(_ name: String) -> Bool { (values[name] as? NSNumber)?.boolValue ?? false }
        func texts(_ name: String) -> [String] { values[name] as? [String] ?? [] }
        func inputs(_ name: String) -> [Input] { (values[name] as? [[String: Any]] ?? []).map(Input.init) }
        func points(_ name: String) -> [SIMD2<Float>] {
            (values[name] as? [[NSNumber]] ?? []).map { SIMD2($0[0].floatValue, $0[1].floatValue) }
        }
        var shift: ShiftState { ["off": .off, "once": .once, "locked": .locked][text("state")]! }
    }

    private static func run(_ call: String, _ i: Input) throws -> Any? {
        try typing(call, i) ?? language(call, i) ?? touch(call, i) ?? words(call, i) ?? emoji(call, i) ?? openAI(call, i) ?? clipboard(call, i)
    }

    private static func orNull(_ value: Any?) -> Any { value ?? NSNull() }

    // MARK: - Typing

    private static func typing(_ call: String, _ i: Input) -> Any? {
        switch call {
        case "characters": return i.text("text").map(String.init)
        case "textToInsert": return TypingRules.textToInsert(dictated: i.text("dictated"), before: i.optionalText("before"))
        case "autoCapitalize": return TypingRules.shouldAutoCapitalize(before: i.optionalText("before"))
        case "doubleSpace": return TypingRules.doubleSpaceReplacement(before: i.optionalText("before"))
        case "canReplace":
            return TypingRules.restyleReplacement(before: i.optionalText("before"), inserted: i.text("inserted"),
                                                  selected: i.optionalText("selected")) != nil
        case "replacementText":
            return TypingRules.restyleReplacementText(i.text("text"), inserted: i.text("inserted"), before: i.optionalText("before"))
        case "shiftTapped": return "\(TypingRules.nextShift(after: i.shift, doubleTap: i.bool("double")))"
        case "shiftBeforeCharacter": return "\(TypingRules.shiftBeforeCharacter(i.shift, shiftHeld: i.bool("held")))"
        case "shiftAfterCharacter": return "\(TypingRules.shiftAfterCharacter(i.shift, shiftHeld: i.bool("held")))"
        case "shiftReleased":
            return "\(TypingRules.shiftAfterHoldRelease(i.shift, typedDuringHold: i.bool("typed"), letterPressed: i.bool("pressed")))"
        case "typedRun":
            var run = TypedRun()
            for step in i.inputs("steps") {
                if let count = step.optionalNumber("delete") { run.deleteBackward(Int(count)) } else {
                    for _ in 0..<Int(step.optionalNumber("times") ?? 1) {
                        run.insert(step.text("insert"), after: step.optionalText("after")?.first)
                    }
                }
            }
            return ["length": run.text.count, "start": String(run.text.prefix(20)), "wholeWords": String(run.wholeWords.prefix(20)),
                    "core": String(run.core.prefix(20)), "replacement": String(run.replacement(fixed: " FIXED ").prefix(20))]
        case "typingContext":
            let context = TypingContext(before: i.optionalText("before"), after: i.optionalText("after"))
            return ["partial": context.partial, "previous": orNull(context.previous), "isWord": context.isWord]
        case "visiblePart": return MessageToFix.visiblePart(i.text("before"))
        case "fixEdit": return MessageToFix.edit(from: i.text("from"), to: i.text("to")).insert
        case "isWorthFixing": return MessageToFix.isWorthFixing(i.text("text"))
        case "isPlausibleFix": return ProofreadPrompt.isPlausible(original: i.text("original"), fixed: i.text("fixed"))
        case "normalizedKey": return orNull(APIKeyFormat.normalized(i.text("key")))
        case "maskedKey": return APIKeyFormat.masked(i.text("key"))
        default: return nil
        }
    }

    // MARK: - Clipboard

    private static func clipboard(_ call: String, _ i: Input) -> Any? {
        guard call == "clips" else { return nil }
        var list = ClipList(), now = Date(timeIntervalSince1970: 1_800_000_000)
        func id(_ text: String) -> UUID { list.clips.first { $0.text == text }?.id ?? UUID() }
        for step in i.inputs("steps") {
            now = max(now + 1, Date(timeIntervalSince1970: 1_800_000_000 + step.number("day") * 86_400))
            if let text = step.optionalText("copy") { list.add(text, now: now) }
            for n in 0..<Int(step.number("copyMany")) { now += 1; list.add("copy \(n + 1)", now: now) }
            if let length = step.optionalNumber("copyLength") { list.add(String(repeating: "a", count: Int(length)), now: now) }
            if let text = step.optionalText("favourite") { list.setFavourite(id(text), true, now: now) }
            if let text = step.optionalText("unfavourite") { list.setFavourite(id(text), false, now: now) }
            if let text = step.optionalText("edit") { list.edit(id(text), to: step.text("to")) }
            if let text = step.optionalText("delete") { list.delete(id(text)) }
            if step.bool("clear") { list.clear() }
        }
        func short(_ clips: [Clip]) -> [String] { clips.map { $0.text.count > 40 ? "\($0.text.count) long" : $0.text } }
        let recent = short(list.recent)
        return ["favourites": short(list.favourites), "count": recent.count, "recent": Array(recent.prefix(4)), "last": orNull(recent.last)]
    }

    // MARK: - Language and prompts

    private static func language(_ call: String, _ i: Input) -> Any? {
        let script = i.optionalText("script").flatMap(OutputScript.init(rawValue:))
        switch call {
        case "languageCommand":
            let parsed = LanguageCommand.parse(i.text("transcript"))
            return ["text": parsed.text, "script": orNull(parsed.script?.rawValue)]
        case "prompt":
            let custom = AppSettings(style: .polish, customCleanupPrompt: i.text("custom"))
            let prompt = custom.hasCustomPrompt ? custom.effectivePrompt(script: script)
                : CleanupPrompt.prompt(for: CleanupLevel(rawValue: i.text("level")) ?? .default, script: script ?? .romanized)
            return ["length": prompt.unicodeScalars.count, "end": String(prompt.suffix(160))]
        case "nextLevel": return CleanupLevel(rawValue: i.text("level"))!.next.rawValue
        default: return nil
        }
    }

    // MARK: - Touch

    private static func keyName(_ key: Key) -> String {
        switch key {
        case .character(let c): c
        case .page(_, let label): "page \(label)"
        default: "\(key)"
        }
    }

    private static func describe(_ release: TouchRollover<Int, String>.Release) -> String {
        switch release {
        case .commit(let key): "commit \(key)"
        case .endHold(let key): "end \(key)"
        case .none: "nothing"
        }
    }

    private static func touch(_ call: String, _ i: Input) -> Any? {
        let page = Int(i.number("page"))
        let size = CGSize(width: i.number("width"), height: i.number("height"))
        func layout() -> (keys: [Key], frames: [CGRect]) {
            let rows = Layouts.rows(page: page)
            return (rows.flatMap { $0 }, Layouts.frames(rows: rows, page: page, in: size, hGap: 4, vGap: 10))
        }
        switch call {
        case "keyFrames":
            let (keys, frames) = layout()
            return zip(keys, frames).map { [keyName($0), $1.minX, $1.minY, $1.width, $1.height] as [Any] }
        case "keyAt":
            let (keys, frames) = layout()
            let characters = keys.map { key -> Character? in if case .character(let c) = key { c.first } else { nil } }
            return KeyTargeting.index(at: CGPoint(x: i.number("x"), y: i.number("y")), in: frames, characters: characters,
                                      previous: i.optionalText("previous")?.first).map { keyName(keys[$0]) }
        case "letterProbability":
            return LetterModel.logProbability(of: i.text("next").first!, after: i.optionalText("previous")?.first)
        case "rollover":
            var rollover = TouchRollover<Int, String>(), log: [String] = []
            for step in i.texts("steps") {
                let parts = step.split(separator: " ").map(String.init), finger = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
                switch parts[0] {
                case "press": log += rollover.begin(finger, on: parts[2], mode: .commitOnRelease).map { "commit \($0)" }
                case "hold": log += rollover.begin(finger, on: parts[2], mode: .hold).map { "commit \($0)" }
                case "move": log.append("moved \(rollover.move(finger, to: parts[2]))")
                case "lift": log.append(describe(rollover.end(finger)))
                case "cancel": log.append(describe(rollover.cancel(finger)))
                case "flush": log += rollover.flush().map { "commit \($0)" }
                case "endHolds": log += rollover.endHolds { $0 == parts[1] }.map { "end \($0)" }
                case "cancelAll": log += rollover.cancelAll().map { "end \($0)" }
                default: return nil
                }
                log.append("pressed \(rollover.pressedKeys.joined(separator: ",")) pending \(rollover.pendingKey ?? "-")")
            }
            return log
        case "isSwipe":
            var detector = SwipeDetector(at: .zero, time: 10, lastLetter: i.optionalNumber("sinceLetter").map { 10 - $0 })
            let speed = i.number("speed"), distance = i.number("distance"), rest = i.number("rest")
            for step in 0...Int(distance / speed * 120) {
                let time = Double(step) / 120
                _ = detector.move(to: SIMD2(Float(time * speed), 0), time: 10 + rest + time)
            }
            return detector.isSwipe
        default: return nil
        }
    }

    // MARK: - Words

    static let list = SwipeWords(contentsOf: folder.appending(path: "../data/swipe-words.bin").standardizedFileURL)!

    /// Learns `messages`: a text, or {"text", "dictated", "unfinished", "times"}.
    private static func learned(_ i: Input) -> LearnedWords {
        var learned = LearnedWords()
        for message in i.values["learned"] as? [Any] ?? [] {
            let m = Input(message as? [String: Any] ?? ["text": message])
            for _ in 0..<Int(m.optionalNumber("times") ?? 1) {
                learned.learn(m.text("text"), isComplete: !m.bool("unfinished"), isDictated: m.bool("dictated"))
            }
        }
        return learned
    }

    private static func words(_ call: String, _ i: Input) -> Any? {
        switch call {
        case "typoDistance":
            let distance = TypoDistance.between(i.text("typed"), i.text("meant"), limit: i.optionalNumber("limit") ?? 3)
            return distance.isFinite ? distance : NSNull()
        case "learnedWords":
            var words = learned(i)
            if i.bool("ownSpelling") { words = words.inTheUsersSpelling() }
            if i.bool("knowingList") { words = words.knowing(list) }
            return ["words": words.words.mapValues { [$0.text, $0.uses, $0.typed] as [Any] }, "pairs": words.pairs.mapValues(\.uses),
                    "swipeWords": words.swipeWords.map(\.text).sorted()]
        case "lean":
            let own = OwnWords(learned(i), notIn: list)
            return own.lean(before: i.text("before"))
        case "suggestions":
            let words = learned(i), own = OwnWords(words, notIn: list)
            let hints = SpellingHints(isKnown: !i.bool("unknown"), corrections: i.texts("corrections"),
                                      completions: i.texts("completions"), names: i.texts("names"))
            return SuggestionRanker.suggestions(for: TypingContext(before: i.text("before"), after: i.optionalText("after")),
                                                hints: hints, learned: words, own: own, lean: own.lean(before: i.text("before")))
        case "swipe":
            let decoder = SwipeDecoder(words: list, layout: .qwerty(rowHeight: 1.44))
            var bonus: ((String) -> Float)?, words = LearnedWords()
            if let before = i.optionalText("before") {
                words = learned(i).inTheUsersSpelling().knowing(list)
                let own = OwnWords(words, notIn: list)
                bonus = SwipeDecoder.familiarity(after: TypingContext(before: before).previous, learned: words, own: own,
                                                 lean: own.lean(before: before))
            }
            return decoder.guesses(for: i.points("path"), times: (i.values["times"] as? [NSNumber] ?? []).map(\.doubleValue),
                                   extras: words.swipeWords, bonus: bonus).map { [$0.word, Double($0.cost)] as [Any] }
        default: return nil
        }
    }

    // MARK: - Emoji

    private static let search = EmojiSearch()

    private static func emoji(_ call: String, _ i: Input) -> Any? {
        switch call {
        case "emojiSearch": return Array(search.results(for: i.text("query"), recents: i.texts("recents")).prefix(12))
        case "emojiTones": return EmojiTone.allCases.map { $0.apply(to: i.text("emoji")) }
        case "emojiHasTones": return EmojiTone.isSupported(by: i.text("emoji"))
        case "emojiHistory":
            var history = EmojiHistory()
            for step in i.texts("steps") {
                let parts = step.split(separator: " ").map(String.init)
                if parts[0] == "tone" { history.setTone(Int(parts[2]).flatMap(EmojiTone.init), for: parts[1]) } else {
                    history.used(history.preferred(parts[1]))
                }
            }
            return history.recents
        default: return nil
        }
    }

    // MARK: - OpenAI

    private static func openAI(_ call: String, _ i: Input) throws -> Any? {
        switch call {
        case "transcriptionTimeout": return OpenAIClient.transcriptionTimeout(audioBytes: Int(i.number("bytes")))
        case "chatTimeout": return OpenAIClient.chatTimeout(length: Int(i.number("length")))
        case "refusal": return "\(OpenAIClient.refusal(status: Int(i.number("status")), body: Data(i.text("body").utf8)))"
        case "chatRequest":
            let body = try OpenAIClient.chatBody(model: "m", system: i.text("system"), user: i.text("user"), length: Int(i.number("length")))
            return try JSONSerialization.jsonObject(with: body)
        case "chatReply": return orNull(OpenAIClient.reply(in: Data(i.text("body").utf8)))
        default: return nil
        }
    }

    // MARK: - Comparing

    /// Numbers may differ in the last digits: the two languages round logarithms differently.
    private static func same(_ a: Any, _ b: Any?) -> Bool {
        switch (a, b) {
        case (is NSNull, is NSNull): return true
        case let (a as String, b as String): return Array(a.unicodeScalars) == Array(b.unicodeScalars)
        case let (a as NSNumber, b as NSNumber):
            return abs(a.doubleValue - b.doubleValue) <= 0.001 * max(1, abs(a.doubleValue))
        case let (a as [Any], b as [Any]): return a.count == b.count && zip(a, b).allSatisfy { same($0, $1) }
        case let (a as [String: Any], b as [String: Any]):
            return Set(a.keys) == Set(b.keys) && a.allSatisfy { same($0.value, b[$0.key]) }
        default: return false
        }
    }

    private static let recording = NSLock()

    private static func record(_ results: [[String: Any]], file: String, path: String) throws {
        recording.lock(); defer { recording.unlock() }
        let url = URL(fileURLWithPath: path)
        var all = (try? JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]) ?? [:]
        all[file] = results.map { $0.mapValues(rounded) }
        try JSONSerialization.data(withJSONObject: all, options: [.sortedKeys, .withoutEscapingSlashes]).write(to: url)
    }

    /// Four decimals are enough to compare, and to read.
    private static func rounded(_ value: Any) -> Any {
        switch value {
        case let number as NSNumber where CFGetTypeID(number) != CFBooleanGetTypeID() && CFNumberIsFloatType(number):
            NSDecimalNumber(string: String(format: "%.4f", number.doubleValue))
        case let list as [Any]: list.map(rounded)
        case let map as [String: Any]: map.mapValues(rounded)
        default: value
        }
    }
}
