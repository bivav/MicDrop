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

    /// The rules every style shares (format and safety), then the script's and the style's. Raw asks nothing; when a
    /// dictation needs a prompt anyway, it is Balanced.
    public static func prompt(for style: WritingStyle, script: OutputScript = .romanized) -> String {
        let rules = style == .polish ? Prompts.levelPolished : Prompts.levelBalanced
        return Prompts.cleanup + "\n" + scriptRules(script) + "\n" + rules + "\n" + transcriptIsBetweenTags
    }

    /// The user's own prompt, and then the rules that keep a dictation a dictation. About language and script the user's
    /// prompt wins, unless the speaker asked for a script.
    public static func custom(_ prompt: String, script: OutputScript?) -> String {
        let language = script.map(scriptRules) ?? Prompts.customLanguage + "\n" + scriptRules(.romanized)
        return prompt + "\n\n" + Prompts.customRules + "\n" + language + "\n" + transcriptIsBetweenTags
    }

    private static let transcriptIsBetweenTags = "The transcript is between <transcript> tags.\n"

    public static func userMessage(for transcript: String) -> String {
        "<transcript>\n\(transcript)\n</transcript>"
    }
}
