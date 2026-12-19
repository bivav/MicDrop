import Foundation
import Testing
@testable import DictationCore

struct CleanupLevelTests {
    private func defaults() throws -> (UserDefaults, () -> Void) {
        let suite = "lvl-\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: suite))
        return (d, { d.removePersistentDomain(forName: suite) })
    }

    @Test func defaultIsBalanced() throws {
        let (d, done) = try defaults(); defer { done() }
        let s = AppSettings.load(from: d)
        #expect(s.cleanupLevel == .balanced)
        #expect(s.effectivePrompt == CleanupPrompt.prompt(for: .balanced))
    }

    @Test func levelRoundTrips() throws {
        let (d, done) = try defaults(); defer { done() }
        for level in CleanupLevel.allCases {
            AppSettings(cleanupLevel: level).save(to: d)
            #expect(AppSettings.load(from: d).cleanupLevel == level)
        }
    }

    @Test func unknownStoredLevelFallsBackToBalanced() throws {
        let (d, done) = try defaults(); defer { done() }
        d.set("extreme", forKey: "cleanupLevel")
        #expect(AppSettings.load(from: d).cleanupLevel == .balanced)
    }

    @Test func customPromptOverridesLevel() {
        let s = AppSettings(cleanupLevel: .light, customCleanupPrompt: "MINE")
        #expect(s.effectivePrompt == "MINE")
    }

    @Test func whitespaceOnlyCustomDoesNotOverride() {
        let s = AppSettings(cleanupLevel: .polished, customCleanupPrompt: "  \n\t ")
        #expect(s.effectivePrompt == CleanupPrompt.prompt(for: .polished))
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
