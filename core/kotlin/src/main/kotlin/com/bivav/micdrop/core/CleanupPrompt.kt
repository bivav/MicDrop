package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Prompts

/** The words are in `shared/data/prompts`. */
public object CleanupPrompt {
    /** Which script Nepali and Hindi are written in. */
    internal fun scriptRules(script: OutputScript) = when (script) {
        OutputScript.ROMANIZED -> Prompts.scriptRomanized
        OutputScript.NEPALI -> Prompts.scriptNepali
        OutputScript.HINDI -> Prompts.scriptHindi
    }

    /**
     * The rules every style shares (format and safety), then the script's and the style's. Raw asks nothing; when a dictation
     * needs a prompt anyway, it is Balanced.
     */
    public fun prompt(style: WritingStyle, script: OutputScript = OutputScript.ROMANIZED): String {
        val rules = if (style == WritingStyle.POLISH) Prompts.levelPolished else Prompts.levelBalanced
        return "${Prompts.cleanup.replace("{language}", Prompts.cleanupLanguage)}\n${scriptRules(script)}\n$rules\n$TRANSCRIPT_IS_BETWEEN_TAGS"
    }

    /**
     * The user's own prompt, and then the rules that keep a dictation a dictation. About language and script the user's
     * prompt wins, unless the speaker asked for a script.
     */
    public fun custom(prompt: String, script: OutputScript?): String {
        val language = if (script == null) "${Prompts.customLanguage}\n${scriptRules(OutputScript.ROMANIZED)}" else scriptRules(script)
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
