/// The words are in `shared/data/prompts`.
public enum CleanupPrompt {
    /// Which script Nepali/Hindi is written in: romanized by default, or Devanagari when the speaker ended
    /// with "in Nepali" / "in Hindi" (see `LanguageCommand`; the command itself is already removed). Or everything in one language.
    static func scriptRules(_ script: OutputScript) -> String {
        switch script {
        case .romanized: Prompts.scriptRomanized
        case .nepali: Prompts.scriptNepali
        case .hindi: Prompts.scriptHindi
        case .always(let language):
            Prompts.always.replacingOccurrences(of: "{LANGUAGE}", with: language.title.uppercased())
                .replacingOccurrences(of: "{language}", with: language.title) + "\n" + ownRules(language)
        }
    }

    private static func ownRules(_ language: WritingLanguage) -> String {
        switch language {
        case .english: Prompts.alwaysEnglish
        case .hinglish: Prompts.alwaysHinglish
        case .hindi: Prompts.alwaysHindi
        case .nepali: Prompts.alwaysNepali
        case .romanizedNepali: Prompts.alwaysRomanizedNepali
        case .punjabi: Prompts.alwaysPunjabi
        case .kannada: Prompts.alwaysKannada
        case .japanese: Prompts.alwaysJapanese
        }
    }

    /// The rules every style shares (format and safety), then the script's and the style's. Raw asks nothing; when a
    /// dictation needs a prompt anyway, it is Balanced.
    public static func prompt(for style: WritingStyle, script: OutputScript = .romanized) -> String {
        prompt(rules: style == .polish ? Prompts.levelPolished : Prompts.levelBalanced, script: script)
    }

    /// The words as they were said, but in the language everything is always written in.
    public static func raw(script: OutputScript) -> String { prompt(rules: Prompts.levelRaw, script: script) }

    static func prompt(rules: String, script: OutputScript) -> String {
        // "Never translate" is not among them when everything is
        let (language, letters) = if case .always = script { (scriptRules(script), "") } else { (Prompts.cleanupLanguage, scriptRules(script) + "\n") }
        return Prompts.cleanup.replacingOccurrences(of: "{language}", with: language) + "\n" + letters + rules + "\n" + transcriptIsBetweenTags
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
