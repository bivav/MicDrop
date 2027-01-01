import Foundation
import Testing
@testable import DictationCore

struct TypingContextTests {
    @Test(arguments: [
        ("see you tomo", "tomo", "you"), ("see you ", "", "you"), ("", "", nil), ("Hel", "Hel", nil),
        ("Done. Wha", "Wha", nil), ("hi\nth", "th", nil), ("i don\u{2019}", "don'", "i"), ("(hel", "hel", nil),
        ("well, th", "th", "well"), ("Really? ", "", nil), ("ok 😂 th", "th", nil), ("SEE Yo", "Yo", "see"),
    ] as [(String, String, String?)])
    func splits(before: String, partial: String, previous: String?) {
        let context = TypingContext(before: before)
        #expect(context.partial == partial)
        #expect(context.previous == previous)
        #expect(context.isWord)
    }

    @Test(arguments: ["me@ex", "a1", "12", "https://ab", "@biv", "#fun", "well,", "ok.", "and/or", "😂"])
    func nothingToSuggestInside(text: String) { #expect(!TypingContext(before: text).isWord) }

    @Test func notInTheMiddleOfAWord() {
        #expect(!TypingContext(before: "scr", after: "een").isWord)
        #expect(TypingContext(before: "scr", after: " een").isWord)
        #expect(TypingContext(before: "scr", after: "").isWord)
    }

    @Test func nilContext() { #expect(TypingContext(before: nil) == TypingContext(before: "")) }
}

struct TypoDistanceTests {
    @Test func likelySlipsAreCloser() {
        #expect(TypoDistance.between("thinf", "thing") < TypoDistance.between("thinf", "think"))
        #expect(TypoDistance.between("teh", "the") < TypoDistance.between("teh", "ten"))
        #expect(TypoDistance.between("im", "i'm") < 0.2)
        #expect(TypoDistance.between("same", "same") == 0)
        #expect(TypoDistance.between("tomorow", "tomorrow") < 0.5)
        #expect(TypoDistance.between("cat", "elephant") == .infinity)
    }
}

struct SuggestionRankerTests {
    private func suggest(_ text: String, _ hints: SpellingHints = SpellingHints(), _ learned: LearnedWords = LearnedWords()) -> [String] {
        SuggestionRanker.suggestions(for: TypingContext(before: text), hints: hints, learned: learned)
    }
    private func unknown(fix: [String] = [], complete: [String] = []) -> SpellingHints {
        SpellingHints(isKnown: false, corrections: fix, completions: complete)
    }

    // Hints are what UITextChecker really answered in the simulator.
    @Test func fixes() {
        #expect(suggest("teh", unknown(fix: ["the", "tea", "ten", "yeh", "feh"])).first == "the")
        #expect(suggest("dont", unknown(fix: ["don't", "done", "Don", "wont", "font"])).first == "don't")
        #expect(suggest("im", unknown(fix: ["in", "I'm", "Imo"])).first == "I'm")
        #expect(suggest("becuase", unknown(fix: ["because"])).first == "because")
        #expect(suggest("thinf", unknown(fix: ["think", "thing", "thief", "thin", "thins"])).first == "thing")
        #expect(suggest("definately", unknown(fix: ["definitely", "defiantly"])).first == "definitely")
        #expect(suggest("screnshot", unknown(fix: ["screenshot"])).first == "screenshot")
    }

    @Test func completes() {
        #expect(suggest("see you tomo", unknown(fix: ["too", "nomo", "fomo", "toro", "toco"],
                                                complete: ["tomorrow", "tomorrow's", "tomography"])).first == "tomorrow")
        #expect(suggest("how are yo", SpellingHints(completions: ["you", "your", "yours", "you're", "young", "you'll"])).first == "you")
        #expect(suggest("peopl", unknown(fix: ["people"], complete: ["people", "people's", "peoples"])).first == "people")
        #expect(suggest("lets go to the restar", unknown(fix: ["restart", "raster", "rester"], complete: ["restart", "restarts"]))
            .contains("restart"))
    }

    @Test func aFinishedWordStaysFirst() {
        #expect(suggest("the", SpellingHints(completions: ["they", "them", "their", "there"])).first == "the")
        #expect(suggest("mic", SpellingHints(completions: ["microwave", "micro", "microphone"])).first == "mic")
    }

    @Test func neverMoreThanThreeAndNoRepeats() {
        for text in ["t", "th", "the ", "i", "wh", "", "so ", "zzz "] {
            let words = suggest(text)
            #expect(words.count <= 3)
            #expect(Set(words.map { $0.lowercased() }).count == words.count)
        }
    }

    @Test func followsTheCaseTyped() {
        let hints = unknown(fix: [], complete: ["screen", "screenshot"])
        #expect(suggest("Scre", hints).allSatisfy { $0.first!.isUppercase })
        #expect(suggest("SCRE", hints).contains("SCREEN"))
        #expect(suggest("on fri", unknown()).contains("Friday"))
        #expect(suggest("ipho", unknown()).first == "iPhone")
    }

    @Test func nextWords() {
        #expect(suggest("how ").first == "are")
        #expect(suggest("Thank ").first == "you")
        #expect(suggest("Done. ").first == "I")
        #expect(suggest("blorp ").count == 3)
        #expect(suggest("me@example.com").isEmpty)
    }

    @Test func learnsTheUsersWords() {
        var learned = LearnedWords()
        learned.learn("kasto cha dai", isComplete: true)
        #expect(!suggest("kas", unknown(), learned).contains("kasto")) // once could be a typo
        learned.learn("Kasto cha", isComplete: true)
        #expect(suggest("kas", unknown(), learned).first == "kasto")
        #expect(suggest("Kas", unknown(), learned).first == "Kasto")
        #expect(suggest("kasto ", unknown(), learned).first == "cha")
        #expect(suggest("kasto", unknown(fix: ["kasha"]), learned).first == "kasto")
    }

    @Test func putsApostrophesIn() {
        // iOS takes these for words, so it has no correction for them.
        for (typed, meant) in [("cant", "can't"), ("thats", "that's"), ("wont", "won't"), ("ill", "I'll"), ("lets", "let's")] {
            #expect(suggest(typed).first == meant)
        }
        #expect(suggest("well").first == "well")
        #expect(suggest("its").first == "its")
        #expect(suggest("its").contains("it's"))
    }

    @Test func anUnfinishedWordBeatsATypo() {
        #expect(suggest("mond", unknown(fix: ["mind", "mono", "bond"])).first == "Monday")
        #expect(suggest("scre", unknown(fix: ["acre", "sere", "sire", "scare", "score"])).first == "screen")
    }

    @Test func leavesUnitsOut() {
        #expect(!suggest("ka", unknown(fix: ["kA", "KA", "la"], complete: ["Kate"])).contains("kA"))
    }

    @Test func namesKeepTheirCapital() {
        var learned = LearnedWords()
        learned.learn("call Asha now", isComplete: true)
        learned.learn("Asha is here", isComplete: true)
        #expect(suggest("with ash", unknown(), learned).first == "Asha")
        #expect(suggest("with sar", SpellingHints(isKnown: false, names: ["Sarita"])).first == "Sarita")
    }

    @Test func isQuickWithAFullMemory() {
        var learned = LearnedWords()
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        for i in 0..<400 {
            learned.learn((0..<20).map { j in String((0..<6).map { letters[(i * 7 + j * 3 + $0 * i) % 26] }) }.joined(separator: " "), isComplete: true)
        }
        let start = ContinuousClock.now
        for text in ["see you tomo", "how ", "thinf", "a"] { _ = suggest(text, unknown(), learned) }
        #expect(ContinuousClock.now - start < .milliseconds(400)) // four lookups, unoptimized build
    }
}

struct LearnedWordsTests {
    @Test func skipsWhatIsNotAWord() {
        var learned = LearnedWords()
        learned.learn("mail me@x.com code 482913 pass hunter2 https://a.b #tag \"fine\"", isComplete: true)
        #expect(Set(learned.words.keys) == ["mail", "code", "pass", "fine"])
        #expect(learned.uses(of: "code", after: "mail") == 0) // not across what was skipped
    }

    @Test func leavesAnUnfinishedWordOut() {
        var learned = LearnedWords()
        learned.learn("see you tomo", isComplete: false)
        #expect(learned.uses(of: "tomo") == 0)
        learned.learn("see you tomo ", isComplete: false)
        #expect(learned.uses(of: "tomo") == 1)
        #expect(learned.uses(of: "you", after: "see") == 2)
    }

    /// "tomorow" corrected in the middle taught it "rrow".
    @Test func thePieceTypedInsideAWordIsNotLearned() {
        var run = TypedRun()
        run.insert("r", after: "o")
        run.insert("row", after: "r")
        run.insert(" is fine", after: "w")
        #expect(run.wholeWords == " is fine")
        run.reset()
        run.insert("rrow", after: " ")
        #expect(run.wholeWords == "rrow")
        run.reset()
        run.insert("rrow", after: nil)
        #expect(run.wholeWords == "rrow")
    }

    @Test func deletingPastTheStartLeavesAPiece() {
        var run = TypedRun()
        run.insert("ab", after: " ")
        run.deleteBackward(4)
        run.insert("cd", after: "x")
        #expect(run.wholeWords == "")
    }

    @Test func pairsStopAtSentences() {
        var learned = LearnedWords()
        learned.learn("ok. see\nyou", isComplete: true)
        #expect(learned.pairs.isEmpty)
    }

    @Test func staysSmallAndKeepsWhatIsUsed() {
        var learned = LearnedWords()
        for _ in 0..<5 { learned.learn("favourite", isComplete: true) }
        func word(_ i: Int) -> String { String(String(i).map { Character(UnicodeScalar(97 + Int(String($0))!)!) }) }
        for chunk in 0..<50 { learned.learn((0..<100).map { word(chunk * 100 + $0) }.joined(separator: " "), isComplete: true) }
        #expect(learned.words.count <= LearnedWords.maxWords)
        #expect(learned.pairs.count <= LearnedWords.maxPairs)
        #expect(learned.uses(of: "favourite") == 5)
    }

    @Test func aDamagedFileIsSetAsideUntilTheyAreCleared() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted() }
        var store = LearnedWordsStore(directory: dir)
        store.writing = .atomic
        try Data("{\"words\": kasto".utf8).write(to: dir.appendingPathComponent("learned-words.json"))
        try Data("another's".utf8).write(to: dir.appendingPathComponent("status.json"))
        #expect(try store.learn("thik", isComplete: true).uses(of: "thik") == 1)
        let aside = try #require(try files().first { $0.hasPrefix("learned-words.damaged-") })
        #expect(try String(contentsOf: dir.appendingPathComponent(aside), encoding: .utf8) == "{\"words\": kasto")
        try store.clear()
        #expect(try files() == ["status.json"])
    }

    /// In the Dictionary: the keyboard, which reads the file again, doesn't learn it again. Only clearing everything forgets that too.
    @Test func whatIsDeletedStaysDeleted() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("learned-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var store = LearnedWordsStore(directory: dir)
        store.writing = .atomic
        _ = try store.learn("kasto cha", isComplete: true)
        #expect(try store.change { $0.remove("Kasto") }.uses(of: "kasto") == 0)
        #expect(try store.learn("kasto cha", isComplete: true).uses(of: "kasto") == 0)
        #expect(try store.load().uses(of: "cha") == 2)
        _ = try store.change { $0.allow(["Kasto"]) }
        #expect(try store.learn("kasto cha", isComplete: true).uses(of: "kasto") == 1)
        _ = try store.change { $0.remove("kasto") }
        try store.clear()
        #expect(try store.learn("kasto", isComplete: true).uses(of: "kasto") == 1)
    }

    @Test func whatIsCorrectedStaysCorrected() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("learned-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var store = LearnedWordsStore(directory: dir)
        store.writing = .atomic
        for _ in 0..<2 { _ = try store.learn("ashaa", isComplete: true) }
        _ = try store.change { $0.correct("ashaa", to: "AShA") }
        for _ in 0..<5 { _ = try store.learn("k asha ashaa", isComplete: true) }
        #expect(try store.load().text(for: "asha") == "AShA")
        #expect(try store.load().uses(of: "ashaa") == 0)
        // An everyday word is written as it is mostly used, also after another correction.
        _ = try store.change { $0.correct("asha", to: "will") }
        for _ in 0..<20 { _ = try store.learn("k Will", isComplete: true) }
        #expect(try store.load().text(for: "will") == "Will")
    }

    /// The keyboard and the app are two programs. Saving a correction closes the keyboard, which then learns what was typed.
    @Test func bothChangesStayWhenTheKeyboardAndTheAppSaveAtOnce() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("learned-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var app = LearnedWordsStore(directory: dir), keyboard = app
        (app.writing, keyboard.writing) = (.atomic, .atomic)
        for _ in 0..<2 { _ = try app.learn("ashaa", isComplete: true) }
        var isFirst = true
        _ = try app.change {
            $0.correct("ashaa", to: "Asha")
            if isFirst { isFirst = false; _ = try? keyboard.learn("kasto", isComplete: true) }
        }
        #expect(try app.load().text(for: "asha") == "Asha")
        #expect(try app.load().uses(of: "kasto") == 1)
    }

    @Test func onlyAWordCanBeLearned() {
        #expect(LearnedWords.word(" O’Neil ") == "O'Neil")
        for typed in ["", "  ", "kasto cha", "k4sto", "a@b", String(repeating: "a", count: 31)] { #expect(LearnedWords.word(typed) == nil) }
    }

    /// Written before words could be deleted.
    @Test func olderFilesAreRead() throws {
        let old = #"{"words":{"cha":{"text":"cha","uses":3,"last":1}},"pairs":{},"messages":1}"#
        var learned = try JSONDecoder().decode(LearnedWords.self, from: Data(old.utf8))
        #expect(learned.uses(of: "cha") == 3)
        learned.remove("cha")
        #expect(try JSONDecoder().decode(LearnedWords.self, from: JSONEncoder().encode(learned)) == learned)
    }

    @Test func storeKeepsAndClears() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var store = LearnedWordsStore(directory: dir)
        #expect(store.writing.contains(.completeFileProtection), "nobody can read them while the phone is locked")
        store.writing = .atomic
        #expect(try store.load() == LearnedWords())
        _ = try store.learn("kasto cha", isComplete: true)
        #expect(try LearnedWordsStore(directory: dir).load().uses(of: "kasto") == 1)
        try store.clear()
        try store.clear()
        // The keyboard still had the old words in memory: learning more must not bring them back.
        #expect(try store.learn("thik", isComplete: true).uses(of: "kasto") == 0)
    }
}
