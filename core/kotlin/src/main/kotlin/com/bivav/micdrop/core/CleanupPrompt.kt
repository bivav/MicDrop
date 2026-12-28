package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Prompts
import java.util.Locale

/** The words are in `shared/data/prompts`. */
public object CleanupPrompt {
    /** Which script Nepali and Hindi are written in, or everything in one language. */
    internal fun scriptRules(script: OutputScript): String = when (script) {
        OutputScript.Romanized -> Prompts.scriptRomanized
        OutputScript.Nepali -> Prompts.scriptNepali
        OutputScript.Hindi -> Prompts.scriptHindi
        is OutputScript.Always -> {
            val name = script.language.title
            Prompts.always.replace("{LANGUAGE}", name.uppercase(Locale.ROOT)).replace("{language}", name) + "\n" + ownRules(script.language)
        }
    }

    private fun ownRules(language: WritingLanguage) = when (language) {
        WritingLanguage.ENGLISH -> Prompts.alwaysEnglish
        WritingLanguage.HINGLISH -> Prompts.alwaysHinglish
        WritingLanguage.HINDI -> Prompts.alwaysHindi
        WritingLanguage.NEPALI -> Prompts.alwaysNepali
        WritingLanguage.ROMANIZED_NEPALI -> Prompts.alwaysRomanizedNepali
        WritingLanguage.PUNJABI -> Prompts.alwaysPunjabi
        WritingLanguage.KANNADA -> Prompts.alwaysKannada
        WritingLanguage.JAPANESE -> Prompts.alwaysJapanese
    }

    /**
     * The rules every style shares (format and safety), then the script's and the style's. Raw asks nothing; when a dictation
     * needs a prompt anyway, it is Balanced.
     */
    public fun prompt(style: WritingStyle, script: OutputScript = OutputScript.Romanized): String =
        prompt(if (style == WritingStyle.POLISH) Prompts.levelPolished else Prompts.levelBalanced, script)

    /** The words as they were said, but in the language everything is always written in. */
    public fun raw(script: OutputScript): String = prompt(Prompts.levelRaw, script)

    private fun prompt(rules: String, script: OutputScript): String {
        // "Never translate" is not among them when everything is.
        val isAlways = script is OutputScript.Always
        val language = if (isAlways) scriptRules(script) else Prompts.cleanupLanguage
        val letters = if (isAlways) "" else scriptRules(script) + "\n"
        return "${Prompts.cleanup.replace("{language}", language)}\n$letters$rules\n$TRANSCRIPT_IS_BETWEEN_TAGS"
    }

    /**
     * The user's own prompt, and then the rules that keep a dictation a dictation. About language and script the user's
     * prompt wins, unless the speaker asked for a script.
     */
    public fun custom(prompt: String, script: OutputScript?): String {
        val language = if (script == null) "${Prompts.customLanguage}\n${scriptRules(OutputScript.Romanized)}" else scriptRules(script)
        return "$prompt\n\n${Prompts.customRules}\n$language\n$TRANSCRIPT_IS_BETWEEN_TAGS"
    }

    private const val TRANSCRIPT_IS_BETWEEN_TAGS = "The transcript is between <transcript> tags.\n"

    public fun userMessage(transcript: String): String = "<transcript>\n$transcript\n</transcript>"
}

/** For Fix: proofread a message, changing nothing but real mistakes. */
public object ProofreadPrompt {
    public const val SYSTEM: String = Prompts.proofread

    public fun userMessage(text: String): String = "<text>\n$text\n</text>"

    /** Whether [fixed] looks like a proofread of [original] rather than a rewrite or a reply: of similar length. */
    public fun isPlausible(original: String, fixed: String): Boolean {
        val before = original.characterCount
        val after = fixed.characterCount
        return after > 0 && after >= before * 0.6 - 4 && after <= before * 1.4 + 8
    }
}
