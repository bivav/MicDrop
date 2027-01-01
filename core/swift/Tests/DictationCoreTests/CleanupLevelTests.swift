import Foundation
import Testing
@testable import DictationCore

struct CleanupLevelTests {
    private func defaults() throws -> (UserDefaults, () -> Void) {
        let suite = "lvl-\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: suite))
        return (d, { d.removePersistentDomain(forName: suite) })
    }

    @Test func thereAreThreeAndBalancedIsOnToBeginWith() throws {
        let (d, done) = try defaults(); defer { done() }
        #expect(WritingStyle.allCases.map(\.title) == ["Raw", "Balanced", "Polish"])
        let s = AppSettings.load(from: d)
        #expect(s.style == .balanced)
        #expect(s.effectivePrompt == CleanupPrompt.prompt(for: .balanced))
    }

    @Test func styleRoundTrips() throws {
        let (d, done) = try defaults(); defer { done() }
        for style in WritingStyle.allCases {
            AppSettings(style: style).save(to: d)
            #expect(AppSettings.load(from: d).style == style)
        }
        d.set("extreme", forKey: "writingStyle")
        #expect(AppSettings.load(from: d).style == .balanced)
    }

    @Test func whatWasChosenBeforeTheThreeIsTakenOver() throws {
        let (d, done) = try defaults(); defer { done() }
        for level in ["light", "balanced", "polished"] {
            d.set(level, forKey: "cleanupLevel")
            #expect(AppSettings.load(from: d).style == .balanced)
        }
        d.set(true, forKey: "keyboardRaw")
        #expect(AppSettings.load(from: d).style == .raw)
        AppSettings(style: .balanced).save(to: d)
        #expect(AppSettings.load(from: d).style == .balanced)
    }

    @Test func thePillGoesThroughAllThree() {
        #expect(WritingStyle.raw.next() == .balanced)
        #expect(WritingStyle.balanced.next() == .polish)
        #expect(WritingStyle.polish.next() == .raw)
        #expect(WritingStyle.polish.next(withRaw: false) == .balanced)
        #expect(WritingStyle.balanced.next(withRaw: false) == .polish)
        #expect(WritingStyle.raw.next(withRaw: false) == .balanced)
    }

    /// For a while there was Shorten in its place.
    @Test func shortenIsBalancedAgain() throws {
        let (d, done) = try defaults(); defer { done() }
        d.set("shorter", forKey: "writingStyle")
        #expect(AppSettings.load(from: d).style == .balanced)
    }

    /// Nothing that was said gets lost in Balanced. Polish says it with less.
    @Test func eachWritesAsItsNameSays() {
        for script in [OutputScript.romanized, .nepali, .hindi, .always(.english), .always(.kannada)] {
            #expect(WritingStyle.balanced.prompt(script: script).contains(Prompts.levelBalanced))
            #expect(WritingStyle.polish.prompt(script: script).contains(Prompts.levelPolished))
            #expect(WritingStyle.raw.prompt(script: script) == WritingStyle.balanced.prompt(script: script))
        }
        #expect(WritingStyle.balanced.prompt().contains("Do NOT condense or summarize; keep every point they made."))
    }

    /// English, Nepali, or both in one sentence: each word as it was said.
    @Test(arguments: [WritingStyle.balanced, .polish]) func whatIsSpokenStaysInItsLanguage(style: WritingStyle) {
        let rules = style.prompt()
        for rule in ["Every word stays in the language it was said in", "Nepali is never turned into Hindi", "\"bistarai-bistarai\"", "never \"chha\"", "\"Annie\"", "\"La la\"", "means yes", "Swear words", "ta, tero, chas", "timi, timro, chau", "tapai, hajur"] {
            #expect(rules.contains(rule), "\(rule)")
        }
        #expect(!WritingStyle.balanced.prompt().contains("(um, uh, like,"))
        // The choices to always write in have rules of their own
        #expect(!style.prompt(script: .always(.romanizedNepali)).contains(Prompts.scriptRomanized))
    }

    /// Who wrote a prompt before the three styles still gets it: it is Polish's now.
    @Test func anOldCustomPromptIsStillUsed() throws {
        let (d, done) = try defaults(); defer { done() }
        d.set("MINE", forKey: "customCleanupPrompt")
        #expect(AppSettings.load(from: d).effectivePrompt == CleanupPrompt.custom("MINE", script: nil))
    }

    @Test func customPromptIsForPolish() {
        #expect(AppSettings(style: .polish, customCleanupPrompt: "MINE").effectivePrompt == CleanupPrompt.custom("MINE", script: nil))
        #expect(AppSettings(style: .balanced, customCleanupPrompt: "MINE").effectivePrompt == WritingStyle.balanced.prompt())
    }

    // MARK: - Always in one language

    @Test func theseCanBeChosen() {
        #expect(WritingLanguage.allCases.map(\.title) == ["English", "Hinglish", "Hindi", "Nepali", "Romanized Nepali", "Punjabi", "Kannada", "Japanese"])
    }

    /// Not both: "never translate" beside "translate" would leave it to chance.
    @Test(arguments: WritingLanguage.allCases)
    func itTakesThePlaceOfTheSpeakersOwnLanguage(language: WritingLanguage) {
        for settings in [AppSettings(style: .polish, writesIn: language), AppSettings(style: .balanced, writesIn: language),
                         AppSettings(style: .polish, customCleanupPrompt: "MINE", writesIn: language)] {
            let p = settings.effectivePrompt
            #expect(p.contains("Output language: \(language.title.uppercased()),") && p.contains("natural, everyday \(language.title)."))
            #expect(p.components(separatedBy: "Output language:").count == 2)
            #expect(p.contains("never answer it") && p.hasSuffix("The transcript is between <transcript> tags.\n"))
            #expect(!p.contains("Never translate") && !p.contains("romanized") && !p.contains("exactly as spoken") && !p.contains("{"))
        }
    }

    /// "Always" is also when Raw is chosen or the mic is held: the words as they were said, in that language.
    @Test(arguments: WritingLanguage.allCases)
    func rawIsInItToo(language: WritingLanguage) {
        for style in WritingStyle.allCases {
            let p = AppSettings(style: style, customCleanupPrompt: "MINE", writesIn: language).effectivePrompt(script: nil, isRaw: true)
            #expect(p.contains("Output language: \(language.title.uppercased()),") && p.contains("Editing level: RAW"))
            #expect(!p.contains("Never translate") && !p.contains("MINE") && !p.contains("BALANCED") && !p.contains("{"))
        }
        // Nothing is typed while it is said: it would be in the wrong language
        #expect(!AppSettings(typesRawLive: true, writesIn: language).typesLive(raw: true))
    }

    @Test func withoutOneNothingIsTranslated() {
        for style in WritingStyle.allCases {
            let p = AppSettings(style: style).effectivePrompt
            #expect(p.contains("Never translate") && p.contains("exactly as spoken") && !p.contains("Output language") && !p.contains("{"))
        }
    }

    private static let letters: [(WritingLanguage, ClosedRange<UInt32>)] = [
        (.english, 0x20...0x7E), (.hinglish, 0x20...0x7E), (.hindi, 0x0900...0x097F), (.nepali, 0x0900...0x097F), (.romanizedNepali, 0x20...0x7E),
        (.punjabi, 0x0A00...0x0A7F), (.kannada, 0x0C80...0x0CFF), (.japanese, 0x3000...0x9FFF),
    ]

    /// The examples are what the model copies: one in the wrong letters would teach it those.
    @Test(arguments: letters)
    func theExamplesAreInItsOwnLetters(language: WritingLanguage, own: ClosedRange<UInt32>) {
        let written = CleanupPrompt.scriptRules(.always(language)).components(separatedBy: "→ \"").dropFirst().map { $0.prefix { $0 != "\"" } }
        #expect(written.count >= 3)
        for text in written {
            let letters = text.unicodeScalars.filter { $0.value > 0x7E && !(0x2010...0x2026).contains($0.value) && $0 != "।" }
            #expect(letters.allSatisfy { own.contains($0.value) }, "\(text)")
            #expect(letters.isEmpty == (own.lowerBound == 0x20), "\(text)")
        }
    }

    /// As people in Nepal text it. Hindi is close, and the model knows more of it.
    @Test func romanizedNepaliIsNepaliAsPeopleTextIt() {
        let rules = CleanupPrompt.scriptRules(.always(.romanizedNepali))
        #expect(rules.contains("never in Devanagari") && rules.contains("Nepali, not Hindi") && rules.contains("ta, timi, tapai"))
        #expect(rules.contains("\"cha\"") && rules.components(separatedBy: "chha").count == 2, "Only to say that it is wrong")
        #expect(AppSettings(writesIn: .nepali).effectivePrompt != AppSettings(writesIn: .romanizedNepali).effectivePrompt)
    }

    /// "… in Nepali" is for this one dictation. "… in English" is English when another language is always written, and
    /// only the letters when none is.
    @Test func whatWasAskedForComesBeforeTheChoice() {
        for language in WritingLanguage.allCases {
            let on = AppSettings(writesIn: language)
            #expect(on.script(asked: nil) == .always(language) && on.script(asked: .romanized) == .always(.english))
            #expect(on.script(asked: .nepali) == .nepali && on.script(asked: .hindi) == .hindi)
        }
        let off = AppSettings()
        #expect(off.script(asked: nil) == nil && off.script(asked: .romanized) == .romanized && off.script(asked: .hindi) == .hindi)
    }

    @Test func whitespaceOnlyCustomDoesNotOverride() {
        let s = AppSettings(style: .polish, customCleanupPrompt: "  \n\t ")
        #expect(s.effectivePrompt == WritingStyle.polish.prompt())
    }

    @Test func hasCustomPromptIgnoresBlank() {
        #expect(!AppSettings().hasCustomPrompt)
        #expect(!AppSettings(customCleanupPrompt: " \n ").hasCustomPrompt)
        #expect(AppSettings(customCleanupPrompt: " x ").hasCustomPrompt)
    }

    @Test func legacyPromptKeyIsIgnored() throws {
        let (d, done) = try defaults(); defer { done() }
        d.set("x", forKey: "cleanupPrompt")
        let s = AppSettings.load(from: d)
        #expect(s.customCleanupPrompt == "")
        #expect(s.effectivePrompt == CleanupPrompt.prompt(for: .balanced))
    }

    @Test func promptsAreDistinctAndShareRules() {
        let prompts = [WritingStyle.balanced, .polish].map { $0.prompt() }
        #expect(Set(prompts).count == 2)
        for p in prompts {
            #expect(p.contains("never answer it"))
            #expect(p.contains("<transcript>"))
        }
    }

    /// Nothing that writes for somebody adds an em dash. The prompts have none either: a model writes as it is written to.
    @Test func nothingAddsAnEmDash() {
        var prompts = [ProofreadPrompt.system]
        for script in [OutputScript.romanized, .nepali, .hindi, .always(.english), .always(.kannada)] {
            prompts += WritingStyle.allCases.map { $0.prompt(script: script) }
            prompts += [CleanupPrompt.custom("MINE", script: script)]
            prompts += [Rewrite.balanced, .polish].map { $0.prompt(isSpoken: true, script: script) }
        }
        prompts += [CleanupPrompt.custom("MINE", script: nil)]
        for p in prompts {
            #expect(p.contains("em dash (U+2014)"))
            #expect(!p.contains("—"))
        }
        #expect(!TranscriptionHint.default.contains("—"))
    }

    /// Dev aid: with DUMP_PROMPTS_DIR set, writes each level's prompt for byte-comparison with prompt-eval/run.sh.
    @Test func dumpPromptsWhenRequested() throws {
        guard let dir = ProcessInfo.processInfo.environment["DUMP_PROMPTS_DIR"] else { return }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let scripts: [(String, OutputScript)] = [("romanized", .romanized), ("nepali", .nepali), ("hindi", .hindi)]
            + WritingLanguage.allCases.map { ("always-\($0)", .always($0)) }
        for (level, style) in [("balanced", WritingStyle.balanced), ("polished", .polish)] {
            for (name, script) in scripts {
                try Data(style.prompt(script: script).utf8)
                    .write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(level)-\(name).txt"))
            }
        }
        try Data(ProofreadPrompt.system.utf8).write(to: URL(fileURLWithPath: dir).appendingPathComponent("proofread.txt"))
    }
}
