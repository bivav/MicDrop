package com.bivav.micdrop.core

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
        val pieces = PIECES.findAll(text).map { it.value }.toList()
        val words = pieces.filterNot { it.isBlank() }.map(::read)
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
                append(word.core)
                val isLast = place == words.size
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
