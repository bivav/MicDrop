/// How much the cleanup step is allowed to change what was said.
public enum CleanupLevel: String, CaseIterable, Sendable, Codable {
    case light, balanced, polished

    public static let `default`: CleanupLevel = .balanced

    public var title: String {
        switch self {
        case .light: Strings.Level.light
        case .balanced: Strings.Level.balanced
        case .polished: Strings.Level.polished
        }
    }

    public var summary: String {
        switch self {
        case .light: Strings.Level.lightSummary
        case .balanced: Strings.Level.balancedSummary
        case .polished: Strings.Level.polishedSummary
        }
    }

    /// The next level when cycling from the keyboard (wraps around).
    public var next: CleanupLevel {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

/// The words are in `shared/data/prompts`.
public enum CleanupPrompt {
    /// Which script Nepali/Hindi is written in: romanized by default, or Devanagari when the speaker ended
    /// with "in Nepali" / "in Hindi" (see `LanguageCommand`; the command itself is already removed).
    static func scriptRules(_ script: OutputScript) -> String {
        switch script {
        case .romanized: Prompts.scriptRomanized
        case .nepali: Prompts.scriptNepali
        case .hindi: Prompts.scriptHindi
        }
    }

    static func levelRules(_ level: CleanupLevel) -> String {
        switch level {
        case .light: Prompts.levelLight
        case .balanced: Prompts.levelBalanced
        case .polished: Prompts.levelPolished
        }
    }

    /// The rules every level shares (format and safety), then the script's and the level's.
    public static func prompt(for level: CleanupLevel, script: OutputScript = .romanized) -> String {
        prompt(rules: levelRules(level), script: script)
    }

    static func prompt(rules: String, script: OutputScript) -> String {
        Prompts.cleanup + "\n" + scriptRules(script) + "\n" + rules + "\n" + transcriptIsBetweenTags
    }

    /// The user's own prompt, and then the rules that keep a dictation a dictation. About language and script the user's
    /// prompt wins, unless the speaker asked for a script.
    public static func custom(_ prompt: String, script: OutputScript?) -> String {
        let language = script.map(scriptRules) ?? Prompts.customLanguage + "\n" + scriptRules(.romanized)
        return prompt + "\n\n" + Prompts.customRules + "\n" + language + "\n" + transcriptIsBetweenTags
    }

    private static let transcriptIsBetweenTags = "The transcript is between <transcript> tags.\n"

    /// The prompt for the default level.
    public static var `default`: String { prompt(for: .default) }

    public static func userMessage(for transcript: String) -> String {
        "<transcript>\n\(transcript)\n</transcript>"
    }
}
