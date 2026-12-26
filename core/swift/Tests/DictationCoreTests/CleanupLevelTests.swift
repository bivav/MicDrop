import Foundation
import Testing
@testable import DictationCore

struct CleanupLevelTests {
    private func defaults() throws -> (UserDefaults, () -> Void) {
        let suite = "lvl-\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: suite))
        return (d, { d.removePersistentDomain(forName: suite) })
    }

    // MARK: - The iPhone's three options

    @Test func thereAreThreeAndPolishIsTheFirst() throws {
        let (d, done) = try defaults(); defer { done() }
        #expect(WritingStyle.allCases.map(\.title) == ["Raw", "Shorten", "Polish"])
        let s = AppSettings.load(from: d)
        #expect(s.style == .polish)
        #expect(s.effectivePrompt == CleanupPrompt.prompt(for: .balanced))
    }

    @Test func styleRoundTrips() throws {
        let (d, done) = try defaults(); defer { done() }
        for style in WritingStyle.allCases {
            AppSettings(style: style).save(to: d)
            #expect(AppSettings.load(from: d).style == style)
        }
        d.set("extreme", forKey: "writingStyle")
        #expect(AppSettings.load(from: d).style == .polish)
    }

    @Test func whatWasChosenBeforeTheThreeIsTakenOver() throws {
        let (d, done) = try defaults(); defer { done() }
        for level in CleanupLevel.allCases {
            d.set(level.rawValue, forKey: "cleanupLevel")
            #expect(AppSettings.load(from: d).style == .polish)
        }
        d.set(true, forKey: "keyboardRaw")
        #expect(AppSettings.load(from: d).style == .raw)
        AppSettings(style: .shorter).save(to: d)
        #expect(AppSettings.load(from: d).style == .shorter)
    }

    @Test func thePillGoesThroughAllThree() {
        #expect(WritingStyle.raw.next() == .shorter)
        #expect(WritingStyle.shorter.next() == .polish)
        #expect(WritingStyle.polish.next() == .raw)
        #expect(WritingStyle.polish.next(withRaw: false) == .shorter)
        #expect(WritingStyle.shorter.next(withRaw: false) == .polish)
        #expect(WritingStyle.raw.next(withRaw: false) == .shorter)
    }

    @Test func shortenAsksForLess() {
        for script in OutputScript.allCases {
            let p = WritingStyle.shorter.prompt(script: script)
            #expect(p.contains("level: SHORT") && p.contains("Keep every fact") && p.contains("never answer it") && p.contains("<transcript>"))
            #expect(p != WritingStyle.polish.prompt(script: script))
        }
    }

    @Test func customPromptIsForPolish() {
        #expect(AppSettings(style: .polish, customCleanupPrompt: "MINE").effectivePrompt == CleanupPrompt.custom("MINE", script: nil))
        #expect(AppSettings(style: .shorter, customCleanupPrompt: "MINE").effectivePrompt == WritingStyle.shorter.prompt())
    }

    @Test func whitespaceOnlyCustomDoesNotOverride() {
        let s = AppSettings(customCleanupPrompt: "  \n\t ")
        #expect(s.effectivePrompt == WritingStyle.polish.prompt())
    }

    // MARK: - Android's levels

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
        let prompts = CleanupLevel.allCases.map { CleanupPrompt.prompt(for: $0) }
        #expect(Set(prompts).count == 3)
        for p in prompts {
            #expect(p.contains("never answer it"))
            #expect(p.contains("<transcript>"))
        }
    }

    @Test func nextCycles() {
        #expect(CleanupLevel.light.next == .balanced)
        #expect(CleanupLevel.balanced.next == .polished)
        #expect(CleanupLevel.polished.next == .light)
    }

    /// Dev aid: with DUMP_PROMPTS_DIR set, writes each level's prompt for byte-comparison with prompt-eval/run.sh.
    @Test func dumpPromptsWhenRequested() throws {
        guard let dir = ProcessInfo.processInfo.environment["DUMP_PROMPTS_DIR"] else { return }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for level in CleanupLevel.allCases {
            for script in OutputScript.allCases {
                try Data(CleanupPrompt.prompt(for: level, script: script).utf8)
                    .write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(level.rawValue)-\(script.rawValue).txt"))
            }
        }
        try Data(ProofreadPrompt.system.utf8).write(to: URL(fileURLWithPath: dir).appendingPathComponent("proofread.txt"))
    }
}
