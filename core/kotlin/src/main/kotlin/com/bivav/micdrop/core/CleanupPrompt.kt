package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Prompts
import com.bivav.micdrop.core.generated.Strings

/** How much the cleanup step is allowed to change what was said. */
public enum class CleanupLevel(public val title: String, public val summary: String) {
    LIGHT(Strings.Level.light, Strings.Level.lightSummary),
    BALANCED(Strings.Level.balanced, Strings.Level.balancedSummary),
    POLISHED(Strings.Level.polished, Strings.Level.polishedSummary),
    ;

    /** The next level when cycling from the keyboard (wraps around). */
    public val next: CleanupLevel get() = entries[(ordinal + 1) % entries.size]
}

/** The words are in `shared/data/prompts`. */
public object CleanupPrompt {
    /** Which script Nepali and Hindi are written in. */
    private fun scriptRules(script: OutputScript) = when (script) {
        OutputScript.ROMANIZED -> Prompts.scriptRomanized
        OutputScript.NEPALI -> Prompts.scriptNepali
        OutputScript.HINDI -> Prompts.scriptHindi
    }

    private fun levelRules(level: CleanupLevel) = when (level) {
        CleanupLevel.LIGHT -> Prompts.levelLight
        CleanupLevel.BALANCED -> Prompts.levelBalanced
        CleanupLevel.POLISHED -> Prompts.levelPolished
    }

    /** The rules every level shares (format and safety), then the script's and the level's. */
    public fun prompt(level: CleanupLevel, script: OutputScript = OutputScript.ROMANIZED): String =
        "${Prompts.cleanup}\n${scriptRules(script)}\n${levelRules(level)}\nThe transcript is between <transcript> tags.\n"

    /** A custom prompt, with the script's rules added when the speaker asked for one. */
    public fun custom(prompt: String, script: OutputScript?): String =
        if (script == null) prompt else "$prompt\n\n${scriptRules(script)}"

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
