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
        for script in OutputScript.allCases {
            #expect(WritingStyle.balanced.prompt(script: script).contains(Prompts.levelBalanced))
            #expect(WritingStyle.polish.prompt(script: script).contains(Prompts.levelPolished))
            #expect(WritingStyle.raw.prompt(script: script) == WritingStyle.balanced.prompt(script: script))
        }
        #expect(WritingStyle.balanced.prompt().contains("Do NOT condense or summarize; keep every point they made."))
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
        for script in OutputScript.allCases {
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
        for (level, style) in [("balanced", WritingStyle.balanced), ("polished", .polish)] {
            for script in OutputScript.allCases {
                try Data(style.prompt(script: script).utf8)
                    .write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(level)-\(script.rawValue).txt"))
            }
        }
        try Data(ProofreadPrompt.system.utf8).write(to: URL(fileURLWithPath: dir).appendingPathComponent("proofread.txt"))
    }
}
