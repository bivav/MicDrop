import CoreGraphics
import Foundation
import Testing
@testable import DictationCore

/// Runs `shared/examples`, which the Kotlin core runs too: the same input must give the same result in both.
/// `tools/examples/record.py` fills in the results of new cases.
struct SharedExamplesTests {
    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../../shared/examples").standardizedFileURL
    static let files = ["typing", "language", "touch", "words", "swipe", "emoji", "openai", "clipboard", "orders"]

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
        try typing(call, i) ?? language(call, i) ?? touch(call, i) ?? words(call, i) ?? emoji(call, i) ?? openAI(call, i) ?? clipboard(call, i) ?? orders(call, i)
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
        case "messageWithRaw":
            return TypingRules.message(i.text("message"), changing: i.text("inserted"), to: i.text("raw"), before: i.text("before"), after: i.text("after"))
        case "undo": return undo(i)
        case "normalizedKey": return orNull(APIKeyFormat.normalized(i.text("key")))
        case "maskedKey": return APIKeyFormat.masked(i.text("key"))
        default: return nil
        }
    }

    /// Keys, dictations and rewrites in a box, and then Undo and Redo: the text after each of those, or "nothing" when it can't.
    private static func undo(_ i: Input) -> [String] {
        var history = EditHistory(), before = i.text("before"), after = "", numbers: [String: UUID] = [:], log: [String] = []
        func dropping(_ end: String) -> String { String(String.UnicodeScalarView(before.unicodeScalars.dropLast(end.unicodeScalars.count))) }
        func change(_ inserted: String, _ removed: String, _ kind: EditHistory.Kind) {
            before = dropping(removed)
            history.add(removed: removed, inserted: inserted, after: before, before: after, as: kind)
            before += inserted
        }
        for step in i.inputs("steps") {
            let whole = step.optionalText("whole").map { name in
                numbers[name] = numbers[name] ?? UUID()
                return EditHistory.Kind.whole(numbers[name]!)
            }
            for key in step.text("type") { change(String(key), "", .typing) }
            for _ in 0..<Int(step.number("delete")) { change("", TypingRules.deleted(by: 1, from: before), .deleting) }
            if let text = step.optionalText("insert") { change(text, step.text("for"), whole ?? .typing) }
            if let text = step.optionalText("before") { (before, after) = (text, step.text("after")) }
            for _ in 0..<Int(step.number("undo")) {
                guard let last = history.undoable(before: before, after: after) else { log.append("nothing"); continue }
                before = dropping(last.inserted) + last.removed
                history.undo()
                log.append(before)
            }
            for _ in 0..<Int(step.number("redo")) {
                guard let next = history.redoable(before: before, after: after) else { log.append("nothing"); continue }
                before = dropping(next.removed) + next.inserted
                history.redo()
                log.append(before)
            }
        }
        return log
    }

    // MARK: - Clipboard

    private static func clipboard(_ call: String, _ i: Input) -> Any? {
        guard call == "clips" || call == "clipNames" else { return nil }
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
            if let text = step.optionalText("name") { list.setName(id(text), step.text("as"), now: now) }
            if let text = step.optionalText("save") { list.save(text, name: step.text("as"), now: now) }
            if step.bool("clear") { list.clear() }
        }
        if call == "clipNames" { return (list.favourites + list.recent).map { [$0.text, orNull($0.name), $0.isFavourite] as [Any] } }
        func short(_ clips: [Clip]) -> [String] { clips.map { $0.text.count > 40 ? "\($0.text.count) long" : $0.text } }
        let recent = short(list.recent)
        return ["favourites": short(list.favourites), "count": recent.count, "recent": Array(recent.prefix(4)), "last": orNull(recent.last)]
    }

    // MARK: - Orders

    private static func orders(_ call: String, _ i: Input) -> Any? {
        switch call {
        case "order": return orNull(Trigger.command(in: i.text("heard")))
        case "orderBeginning": return "\(Trigger.beginning(of: i.text("heard"), whole: i.bool("whole")))"
        case "knownOrder": return orNull(SpokenOrder.known(in: i.text("heard")).map { "\($0)" })
        case "orderResult": return orNull(SpokenOrder.result(in: i.text("reply")).map { [$0.place.rawValue, $0.text] })
        case "orderQuestion": return SpokenOrder.user(i.text("heard"), on: i.text("text"))
        case "orderPrompt":
            let language = WritingLanguage.allCases.first { "\($0)" == i.optionalText("language") }
            let prompt = SpokenOrder.system(writesIn: language, names: i.texts("names"), saved: i.texts("saved"))
            return ["length": prompt.unicodeScalars.count, "end": String(prompt.suffix(160))] as [String: Any]
        case "savedKind":
            let text = i.text("text"), kind = SavedKind.of(text)
            // Apple's own finds others on an iPhone than on a Mac, and Android has none
            return kind == .address && !AddressText.isOne(text) ? "only Apple knows it" : orNull(kind?.rawValue)
        case "savedName": return orNull(SpokenOrder.name(in: i.text("heard")))
        case "savedLabels": return SavedText.labels(saved(i).favourites.map(SavedText.init))
        case "savedOrder", "savedMeant":
            let list = saved(i), texts = list.favourites.map(SavedText.init)
            switch call == "savedOrder" ? SpokenOrder.saved(in: i.text("heard"), of: texts) : SpokenOrder.saved(called: i.text("answer"), in: i.text("heard"), of: texts) {
            case .one(let id): return list.clips.first { $0.id == id }!.text
            case .several(let name): return ["asks": orNull(name)]
            case nil: return NSNull()
            }
        default: return nil
        }
    }

    private static func saved(_ i: Input) -> ClipList {
        var list = ClipList()
        for (place, clip) in i.inputs("saved").enumerated() {
            list.save(clip.text("text"), name: clip.text("name"), now: Date(timeIntervalSince1970: 1_800_000_000 + Double(place)))
        }
        return list
    }

    // MARK: - Language and prompts

    private static let scripts: [OutputScript] = [.romanized, .nepali, .hindi]

    private static func language(_ call: String, _ i: Input) -> Any? {
        let script = i.optionalText("script").flatMap { name in Self.scripts.first { "\($0)" == name } }
        let style = WritingStyle(rawValue: i.text("style")) ?? .default, rewrite: Rewrite = i.text("rewrite") == "polish" ? .polish : .balanced
        func short(_ prompt: String) -> [String: Any] { ["length": prompt.unicodeScalars.count, "end": String(prompt.suffix(160))] }
        switch call {
        case "languageCommand":
            let parsed = LanguageCommand.parse(i.text("transcript"))
            return ["text": parsed.text, "script": orNull(parsed.script.map { "\($0)" }), "asSaid": parsed.asSaid]
        case "prompt":
            return short(AppSettings(style: style, customCleanupPrompt: i.text("custom")).effectivePrompt(script: script))
        case "nextStyle": return style.next(withRaw: !i.bool("isListening")).rawValue
        case "rawText": return RawText.write(i.text("text"), isGrowing: i.bool("isGrowing"))
        case "spelled":
            let said = LanguageCommand.Parsed(text: i.text("text"), script: script)
            return ["needs": said.needsSpelling, "written": said.asSaid(spelled: i.text("answer"))]
        case "englishLetters": return EnglishLetters.spellOut(i.text("text"))
        case "rewritePrompt": return short(rewrite.prompt(isSpoken: i.bool("isSpoken"), script: script))
        case "rewriteVerdict":
            return "\(rewrite.verdict(original: i.text("original"), answer: i.text("answer"), isSpoken: i.bool("isSpoken")))"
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

    /// Learns `messages`: a text, or {"text", "dictated", "unfinished", "times"}. {"remove"} and {"allow"} are what the Dictionary does.
    private static func learned(_ i: Input) -> LearnedWords {
        var learned = LearnedWords()
        for message in i.values["learned"] as? [Any] ?? [] {
            let m = Input(message as? [String: Any] ?? ["text": message])
            if let word = m.optionalText("remove") { learned.remove(word); continue }
            if let word = m.optionalText("correct") { learned.correct(word, to: m.text("to")); continue }
            if m.values["allow"] != nil { learned.allow(m.texts("allow")); continue }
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
            words = words.spelled(as: i.texts("mine"))
            return ["words": words.words.mapValues { [$0.text, $0.uses, $0.typed] as [Any] }, "pairs": words.pairs.mapValues(\.uses),
                    "swipeWords": words.swipeWords.map(\.text).sorted()]
        case "learnedList": return learned(i).shown(notIn: list, besides: i.texts("mine"))
        case "typedWords": return SpokenNames.typed(i.texts("mine"), notIn: list)
        case "changedNames": return SpokenNames.changing(i.text("old"), to: i.text("typed"), in: i.texts("mine"))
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
        case "liveAddress": return LiveSession.url(server: URL(string: i.text("server"))!).absoluteString
        case "liveSettings": return LiveSession.settings(words: i.texts("words"))
        case "liveSound": return LiveSession.sound(Data(i.text("sound").utf8))
        case "liveEnd": return LiveSession.end
        case "liveEvent":
            switch LiveSession.event(in: i.text("message")) {
            case .more(let text): return ["more": text]
            case .whole(let text): return ["whole": text]
            case .problem: return "problem"
            case .other: return "other"
            }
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
