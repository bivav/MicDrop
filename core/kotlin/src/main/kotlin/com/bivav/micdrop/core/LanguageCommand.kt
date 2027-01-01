package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Strings

/** The language and letters a dictation is written in. */
public sealed interface OutputScript {
    /** Nepali and Hindi in English letters, as people text ("k cha bro"). The default. */
    public data object Romanized : OutputScript

    /** Nepali words in Devanagari, English words in English letters. */
    public data object Nepali : OutputScript

    /** Hindi words in Devanagari, English words in English letters. */
    public data object Hindi : OutputScript

    /** Everything in this language, whatever was spoken: the choice in Settings. Never what was said at the end, see [LanguageCommand]. */
    public data class Always(val language: WritingLanguage) : OutputScript
}

/** What can be chosen in Settings to always write in. */
public enum class WritingLanguage(public val title: String) {
    ENGLISH(Strings.Language.english),
    HINGLISH(Strings.Language.hinglish),
    HINDI(Strings.Language.hindi),
    NEPALI(Strings.Language.nepali),
    ROMANIZED_NEPALI(Strings.Language.romanizedNepali),
    PUNJABI(Strings.Language.punjabi),
    KANNADA(Strings.Language.kannada),
    JAPANESE(Strings.Language.japanese),
}

/** A spoken language command at the very end of a dictation: "… in Nepali", "… Hindi mein", "… in English". */
public object LanguageCommand {
    /** [text] is without the command. [script] is null when none was spoken (use the default). */
    public data class Parsed(val text: String, val script: OutputScript?) {
        /** The words as they were said, to type: in English letters, unless others were asked for. */
        val asSaid: String
            get() = RawText.write(if (script == OutputScript.Nepali || script == OutputScript.Hindi) text else EnglishLetters.spellOut(text))

        /**
         * It was heard in Nepali letters, with words that can be English ones. No rule knows how all of those are spelled: see
         * [OpenAIClient.asSaid].
         */
        val needsSpelling: Boolean
            get() = (script == null || script == OutputScript.Romanized) && HeardEnglish.isIn(text)

        /** With the English words as [answer] spells them. Nothing else of it is taken: Raw is never anything else than what was said. */
        internal fun asSaid(answer: String): String =
            if (needsSpelling) copy(text = HeardEnglish.write(answer, text)).asSaid else asSaid
    }

    private val ignoringCase = setOf(RegexOption.IGNORE_CASE)

    /** Latin and Devanagari spellings the transcriber produces for the language names. */
    private const val LANGUAGE =
        "nepali|nepaali|napali|nepalese|hindi|hindee|english|नेपाली|हिंदी|हिन्दी|अंग्रेजी|अङ्ग्रेजी|इंग्लिश"

    private val command = Regex(
        """(?:^|(?<=[\s,.;:!?।…—-]))""" +
            """(?:(?:(?:and|now)\s+)?(?:in|इन)\s+($LANGUAGE)(?:\s+(?:language|script|भाषा))?""" +
            """|($LANGUAGE)\s*(?:भाषामा|मा|में|मे|ma|maa|mein|mai|me))""" +
            """(?:\s+(?:please|pls|plz))?[\s.,!?।…]*$""",
        ignoringCase,
    )

    /** "… write it" right before "in Nepali" belongs to the command, unless someone does it: "I can write it in Nepali". */
    private val request = Regex(
        """(?:^|(?<!\b(?:i|you|we|they|he|she|people|to|or|how|can|can't|cannot|could|would|will|should|must|not|don't|""" +
            """didn't|never|always|only|just|let's|me|him|her|them|did|do|does|and|now|then|please|""" +
            """i'll|you'll|we'll|they'll|he'll|she'll)\s))""" +
            """\b(?:(?:and|now|then|please)\s+)*(?:write|type|say|send)(?:\s+(?:it|this|that))?$""",
        ignoringCase,
    )

    /** The sentence itself is about a language: "How do you say that in Nepali?", "The movie is in Hindi." */
    private val aboutLanguage = Regex(
        """\b(?:say|says|said|saying|speak|speaks|spoke|spoken|speaking|talk|talks|talked|talking|write|writes|wrote|""" +
            """written|writing|read|reads|reading|spell|pronounce|translate|translated|called)(?:\s+\S+){0,2}$""" +
            """|\bhow\b.*\b(?:say|spell|write|pronounce|translate)\b""" +
            """|\bwhat\b.*\b(?:does\b.*\bmean|do\s+(?:you|they|we)\s+call)\b""" +
            """|(?:\b(?:is|are|was|were|be|been|isn't|wasn't)|\b(?:it|that|he|she|what)['’]s)$""",
        ignoringCase,
    )

    private const val CLAUSE_ENDS = ".,;:!?।…—\n"
    private const val LOOSE_ENDS = ",;:—-"

    /** Splits a trailing language command off [transcript]. One that is only a command is left as it is. */
    public fun parse(transcript: String): Parsed {
        val nothing = Parsed(transcript, null)
        val match = command.find(transcript) ?: return nothing
        val inLanguage = match.groups[1]?.value
        val name = (inLanguage ?: match.groups[2]?.value).orEmpty().lowercase()
        var before = transcript.substring(0, match.range.first)
        if (inLanguage != null) {
            val start = before.indexOfLast { it in CLAUSE_ENDS } + 1
            val clause = before.substring(start).trimmed().replace('’', '\'')
            val asked = request.find(clause)
            if (asked != null) {
                before = before.substring(0, start) + " " + clause.substring(0, asked.range.first)
            } else if (aboutLanguage.containsMatchIn(clause)) {
                return nothing
            }
        }
        // Keep the punctuation that ends a sentence before the command. Drop a dangling comma or dash.
        val text = before.trim { it.isSpace() || it in LOOSE_ENDS }
        if (text.isEmpty()) return nothing
        return Parsed(text, script(name))
    }

    private fun script(name: String) = when (name) {
        "nepali", "nepaali", "napali", "nepalese", "नेपाली" -> OutputScript.Nepali
        "hindi", "hindee", "हिंदी", "हिन्दी" -> OutputScript.Hindi
        else -> OutputScript.Romanized
    }
}
