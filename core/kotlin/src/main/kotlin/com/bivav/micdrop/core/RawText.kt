package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.DevanagariData

/** Raw as people text it: ".." where there is a gap, and no commas or full stops. By rules, without the internet. */
public object RawText {
    private enum class Sign { NONE, COMMA, STOP, QUESTION }

    /** A word, the sign after it, and the quotation marks and brackets that close behind that. */
    private class Word(val core: String, val sign: Sign = Sign.NONE, val end: String = "")

    /** A comma is a gap only between parts of at least so many words. */
    private const val LONG_PART = 4
    private const val GAP = ".."
    private const val CLOSING = "\"'”’)]"
    private const val SIGNS = ".,…।"
    private val PIECES = Regex("\\s+|\\S+")

    /** They keep their full stop. */
    private val SHORT = setOf("mr", "mrs", "ms", "dr", "prof", "st", "jr", "sr", "vs", "etc", "approx", "rs")

    /** [isGrowing]: more is being said, so what the last sign becomes isn't known yet, and it is left out. */
    public fun write(text: String, isGrowing: Boolean = false): String {
        val pieces = PIECES.findAll(laughNote.replace(text, "haha")).map { it.value }.toList()
        val said = pieces.filterNot { it.isBlank() }
        val words = said.map(::read)
        val laughs = laughs(said)
        var place = 0
        var sinceGap = 0
        var hasGap = false
        return buildString {
            for (piece in pieces) {
                if (piece.isBlank()) {
                    append(piece)
                    continue
                }
                val word = words[place++]
                sinceGap++
                append(spoken(word.core))
                val isLast = place == words.size
                val laugh = laughs.find { place - 1 in it.words }
                if (laugh != null) {
                    append(word.end)
                    if (place - 1 == laugh.words.last) {
                        sinceGap = 0
                        if (!laugh.hasEmoji && !(isLast && isGrowing)) append(" ").append(DevanagariData.laughEmoji)
                    }
                    continue
                }
                val isGap = when (word.sign) {
                    Sign.STOP -> !isLast || hasGap && !isGrowing
                    Sign.COMMA -> !isLast && sinceGap >= LONG_PART && isLong(words.drop(place))
                    else -> false
                }
                if (isGap) {
                    append(GAP)
                    hasGap = true
                }
                if (isGap || word.sign == Sign.QUESTION) sinceGap = 0
                append(word.end)
            }
        }
    }

    // A laugh

    /** Where somebody laughs. [hasEmoji]: there is one already. */
    private class Laugh(val words: IntRange, val hasEmoji: Boolean)

    private val laugh = pattern(DevanagariData.laughs)
    private val laughApart = pattern(DevanagariData.laughsApart)

    /** "[laughter]", "(laughs)" and "*laughing*", which are "haha". */
    private val laughNote = Regex("[\\[(*](?:" + either(DevanagariData.laughNotes) + ")[\\])*]", RegexOption.IGNORE_CASE)
    private fun pattern(list: String) = Regex(either(list))
    private fun either(list: String) = list.trim().split(Regex("\\s+")).joinToString("|")

    /** "hahaha", or "ha" twice in a row, which once can be Nepali. */
    private fun laughs(words: List<String>): List<Laugh> = buildList {
        var start = 0
        while (start < words.size) {
            val run = words.subList(start, words.size).asSequence().map(::isWholeLaugh).takeWhile { it != null }.toList()
            val end = start + run.size
            if (true in run || run.size >= 2) add(Laugh(start until end, words.subList(maxOf(0, start - 1), minOf(end + 1, words.size)).any(::hasEmoji)))
            start = maxOf(end, start + 1)
        }
    }

    /** False for one "ha", and null for anything else. */
    private fun isWholeLaugh(text: String): Boolean? {
        val word = text.lowercase().trim { !it.isLetter() && it.category !in LETTER_SIGNS }.replace("-", "")
        return if (laugh.matches(word)) true else if (laughApart.matches(word) && '?' !in text) false else null
    }

    private val LETTER_SIGNS = setOf(CharCategory.COMBINING_SPACING_MARK, CharCategory.NON_SPACING_MARK)

    private fun hasEmoji(text: String) = text.any { it.isSurrogate() || it in '\u2190'..'\u2BFF' }

    // As it is spoken

    private val spokenWords = Nepali.pairs(DevanagariData.spokenWords)
    private val spokenEndings = Nepali.pairs(DevanagariData.spokenEndings)

    /** Nepali as it is spoken, not as in books: "pariraheko" is "parirako". Only a whole word, with no sign inside, as links have. */
    private fun spoken(text: String): String {
        val first = text.indexOfFirst(Char::isLetter)
        if (first < 0) return text
        val last = text.indexOfLast(Char::isLetter)
        val word = text.substring(first, last + 1)
        val small = word.lowercase()
        if (!word.all(Char::isLetter) || word.drop(1) != small.drop(1)) return text
        val short = spokenWords[small]
            ?: spokenEndings.entries.find { small.length > it.key.length && small.endsWith(it.key) }?.let { small.dropLast(it.key.length) + it.value }
            ?: return text
        return text.substring(0, first) + (if (word[0].isUpperCase()) short.replaceFirstChar(Char::uppercase) else short) + text.substring(last + 1)
    }

    /** Whether there are enough words before the next sign, or the end. */
    private fun isLong(words: List<Word>): Boolean {
        val next = words.indexOfFirst { it.sign != Sign.NONE }
        return (if (next < 0) words.size else next + 1) >= LONG_PART
    }

    private fun read(word: String): Word {
        val open = word.trimEnd { it in CLOSING }
        val end = word.substring(open.length)
        val core = open.trimEnd { it in SIGNS }
        val signs = open.substring(core.length)
        return when {
            core.isEmpty() -> Word(word)
            core.last() == '?' || core.last() == '!' -> Word(core, Sign.QUESTION, end)
            signs.isEmpty() -> Word(word)
            signs.all { it == ',' } -> Word(core, Sign.COMMA, end)
            signs == "." && isShort(core) -> Word(word)
            else -> Word(core, Sign.STOP, end)
        }
    }

    /** Dr. and a.m., and a name's first letter. */
    private fun isShort(text: String): Boolean {
        val word = text.trimStart { !it.isLetterOrDigit() }
        if (word.length == 1) return word[0].isUpperCase() && word != "I"
        val parts = word.split(".")
        return word.lowercase() in SHORT || parts.size > 1 && parts.all { it.length == 1 && it[0].isLetter() }
    }
}
