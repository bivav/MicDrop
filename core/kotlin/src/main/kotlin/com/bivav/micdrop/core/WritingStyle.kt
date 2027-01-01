package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Prompts
import com.bivav.micdrop.core.generated.Strings

/** How what you say is written, and what can be done with a message: the same three everywhere. */
public enum class WritingStyle(public val title: String, public val summary: String) {
    RAW(Strings.Level.raw, Strings.Settings.rawSummary),
    BALANCED(Strings.Level.balanced, Strings.Settings.balancedSummary),
    POLISH(Strings.Strip.polish, Strings.Settings.polishSummary),
    ;

    /** The next one, for the button on the keyboard. A dictation that is already being tidied up can't become Raw. */
    public fun next(withRaw: Boolean = true): WritingStyle {
        val all = entries.filter { withRaw || it != RAW }
        return all[(all.indexOf(this) + 1) % all.size]
    }
}

/** What an option of the row does to the message. Polish goes one step further with every press. */
public enum class Rewrite {
    POLISH,
    BALANCED,
    ;

    /** [isSpoken]: the message is as it was said, not written yet. [script]: what the dictation in it was asked to be in, or what all of them are in. */
    public fun prompt(isSpoken: Boolean = false, script: OutputScript? = null): String {
        val language = when (script) {
            null, OutputScript.Romanized -> Prompts.rewriteRomanized
            else -> CleanupPrompt.scriptRules(script)
        }
        return (if (this == POLISH) Prompts.polish else Prompts.balanced)
            .replace("{emojis}", if (isSpoken) Prompts.emojis else Prompts.emojisNone)
            .replace("{language}", if (isSpoken) "${Prompts.rewriteSpoken}\n\n$language" else language)
    }

    public enum class Verdict {
        GOOD,

        /** It came back as it was: there is no next step. */
        NO_FURTHER,

        /** It can't be a rewrite: an answer to the message, or a number or a link is gone. */
        REFUSED,
    }

    /**
     * What was said can take a number or a link back, so [isSpoken] words don't have to keep every one. [OutputScript.Always]:
     * it can be a translation, which can be longer than what was said, also when it is short.
     */
    public fun verdict(original: String, answer: String, isSpoken: Boolean = false, script: OutputScript? = null): Verdict {
        val rewritten = answer.trimmed()
        if (rewritten.isEmpty()) return Verdict.REFUSED
        if (rewritten == original) return Verdict.NO_FURTHER
        val before = original.characterCount
        val after = rewritten.characterCount
        // A Chinese or Nepali letter says more than an English one, and takes more bytes.
        val room = if (isSpoken && script is OutputScript.Always) original.encodeToByteArray().size else before
        val isPlausible = after <= 1.6 * room + 24 && // longer than this it is an answer
            if (isSpoken) after >= 0.12 * before
            else after >= minOf(0.45 * before, 12 + 0.2 * before) && keepsNumbers(original, rewritten) && keepsLinks(original, rewritten)
        return if (isPlausible) Verdict.GOOD else Verdict.REFUSED
    }

    private companion object {
        /** The digit it is in any script: १ is 1. */
        fun digit(character: String): Char? {
            val point = character.codePointAt(0)
            return if (Character.getType(point) == Character.DECIMAL_DIGIT_NUMBER.toInt()) '0' + Character.digit(point, 10) else null
        }

        /** Two digits or more: a single one may be a word ("2nite", "4 u"). 10,000 is still 10000, and so is १००००. */
        fun keepsNumbers(original: String, rewritten: String): Boolean {
            val digits = rewritten.characters().mapNotNull(::digit).joinToString("")
            val numbers = original.characters().joinToString("") { (digit(it) ?: ' ').toString() }.tokens()
            return numbers.all { it.length < 2 || it in digits }
        }

        fun keepsLinks(original: String, rewritten: String): Boolean {
            val after = rewritten.lowercase()
            return original.lowercase().tokens().map { word -> word.trim { it in ".,!?;:()[]<>\"'“”‘’" } }.filter(::isLink).all { it in after }
        }

        /** A link, a mail address or a @name. Without "https" only when it can't be two words with a forgotten space ("ok.so"). */
        fun isLink(word: String): Boolean {
            if ("://" in word || word.startsWith("www.")) return true
            val at = word.indexOf('@')
            if (at >= 0) return if (at == 0) word.length > 1 else '.' in word.substring(at)
            val site = word.substringBefore('/')
            if ('.' !in site || site.startsWith(".") || site.characters().none { it.isLetter() }) return false
            return site.length < word.length || site.substringAfterLast('.') in setOf("com", "org", "net", "edu", "gov", "io", "np")
        }
    }
}
