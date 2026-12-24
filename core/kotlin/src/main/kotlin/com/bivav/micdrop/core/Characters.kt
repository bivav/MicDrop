package com.bivav.micdrop.core

/*
 * Text as people see it. A Kotlin `Char` is half an emoji, so nothing here counts, cuts or deletes by `Char`.
 * The rules are Unicode's (UAX #29), written out so that every phone and desktop splits text the same way.
 */

private const val ZWJ = 0x200D

/** The characters a person sees: 👍🏽 and 🇳🇵 are one each. */
public fun String.characters(): List<String> {
    val out = ArrayList<String>(length)
    var start = 0
    while (start < length) {
        val end = endOfCharacter(start)
        out += substring(start, end)
        start = end
    }
    return out
}

public val String.characterCount: Int
    get() {
        var count = 0
        var at = 0
        while (at < length) {
            at = endOfCharacter(at)
            count++
        }
        return count
    }

public fun String.takeCharacters(count: Int): String {
    var at = 0
    repeat(count) { if (at < length) at = endOfCharacter(at) }
    return substring(0, at)
}

public fun String.dropCharacters(count: Int): String = substring(takeCharacters(count).length)

public fun String.takeLastCharacters(count: Int): String = characters().takeLast(count).joinToString("")

public fun String.dropLastCharacters(count: Int): String = characters().dropLast(count).joinToString("")

/**
 * How many UTF-16 units backspace removes: a whole emoji, but one sign at a time in Devanagari and its relatives,
 * where people expect to take back a vowel sign without losing the letter. 0 for empty text.
 */
public fun lengthToDelete(before: String): Int {
    val last = before.characters().lastOrNull() ?: return 0
    val isIndic = last.codePoints().anyMatch { it in 0x0900..0x0DFF }
    return if (isIndic) Character.charCount(last.codePointBefore(last.length)) else last.length
}

private fun String.endOfCharacter(start: Int): Int {
    var previous = codePointAt(start)
    var at = start + Character.charCount(previous)
    if (previous == '\r'.code) return if (at < length && this[at] == '\n') at + 1 else at
    if (isControl(previous)) return at
    var flags = if (isFlagLetter(previous)) 1 else 0
    var hasPicture = isPicture(previous)
    // After a consonant and a virama the next consonant belongs to the same character: स्त.
    var joinsConsonant = false
    while (at < length) {
        val next = codePointAt(at)
        val joins = when {
            isControl(next) -> false
            isExtending(next) -> true
            previous == ZWJ && hasPicture && isPicture(next) -> true
            isFlagLetter(previous) && isFlagLetter(next) && flags % 2 == 1 -> true
            joinsConsonant && isIndicConsonant(next) -> true
            else -> isHangulPair(previous, next)
        }
        if (!joins) break
        if (isFlagLetter(next)) flags++
        if (isPicture(next)) hasPicture = true
        joinsConsonant = isVirama(next) || (joinsConsonant && isExtending(next))
        previous = next
        at += Character.charCount(next)
    }
    return at
}

private fun isControl(c: Int) = c == '\r'.code || c == '\n'.code || Character.getType(c) == Character.CONTROL.toInt()

/** Marks, joiners, skin tones and tags: they go on with the character before them. */
private fun isExtending(c: Int): Boolean = c == ZWJ || c == 0x200C || c in 0x1F3FB..0x1F3FF || c in 0xE0020..0xE007F ||
    when (Character.getType(c).toByte()) {
        Character.NON_SPACING_MARK, Character.ENCLOSING_MARK, Character.COMBINING_SPACING_MARK -> true
        else -> false
    }

private fun isFlagLetter(c: Int) = c in 0x1F1E6..0x1F1FF

private fun isPicture(c: Int) =
    c in 0x1F000..0x1FAFF && !isFlagLetter(c) || c in 0x2190..0x2BFF || c == 0xA9 || c == 0xAE || c in 0x3030..0x3299

private fun isVirama(c: Int) =
    c == 0x094D || c == 0x09CD || c == 0x0ACD || c == 0x0B4D || c == 0x0C4D || c == 0x0D4D

private fun isIndicConsonant(c: Int) =
    c in 0x0900..0x0D7F && Character.getType(c) == Character.OTHER_LETTER.toInt()

private fun isHangulPair(a: Int, b: Int): Boolean {
    val vowelOrFinal = b in 0x1160..0x11FF
    val initial = a in 0x1100..0x115F
    return vowelOrFinal && (initial || a in 0x1160..0x11FF || a in 0xAC00..0xD7A3) || initial && b in 0x1100..0x115F
}

// What kind of character it is, judged by its first code point.

internal fun String.isLetter(): Boolean = isNotEmpty() && Character.isAlphabetic(codePointAt(0))

internal fun String.isNumber(): Boolean = isNotEmpty() && when (Character.getType(codePointAt(0)).toByte()) {
    Character.DECIMAL_DIGIT_NUMBER, Character.LETTER_NUMBER, Character.OTHER_NUMBER -> true
    else -> false
}

internal fun String.isUpper(): Boolean = isNotEmpty() && Character.isUpperCase(codePointAt(0))

internal fun String.isSpace(): Boolean = isNotEmpty() && this[0].isSpace()

internal fun String.isNewline(): Boolean = isNotEmpty() && this[0].isNewline()

// No white space is longer than one unit, or part of a longer character, so these are safe on a `Char`.

internal fun Char.isSpace(): Boolean = Character.isWhitespace(this) || Character.isSpaceChar(this) || this == '\u0085'

internal fun Char.isNewline(): Boolean = this in '\n'..'\r' || this == '\u0085' || this == '\u2028' || this == '\u2029'

/** Like [trim], for every kind of space. */
internal fun String.trimmed(): String = trim { it.isSpace() }

/** The parts between white space. */
internal fun String.tokens(): List<String> = splitWhere { it.isSpace() }

internal inline fun String.splitWhere(isSeparator: (Char) -> Boolean): List<String> {
    val out = ArrayList<String>()
    var start = -1
    for (i in indices) {
        if (isSeparator(this[i])) {
            if (start >= 0) out += substring(start, i)
            start = -1
        } else if (start < 0) {
            start = i
        }
    }
    if (start >= 0) out += substring(start)
    return out
}
