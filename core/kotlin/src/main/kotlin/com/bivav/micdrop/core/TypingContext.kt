package com.bivav.micdrop.core

/**
 * What suggestions need to know about the text before the cursor. [after] is the text after it: inside a word there is
 * nothing to suggest, since only the part before the cursor could be replaced.
 */
public class TypingContext(before: String?, after: String? = null) {
    /** The word being typed, as typed. Empty after a space. */
    public val partial: String

    /** The word before it in the same sentence, lowercased. Null at the start of one. */
    public val previous: String?

    /** False inside something that isn't a plain word (a number, link, email or handle): nothing to suggest. */
    public val isWord: Boolean

    init {
        val text = before.orEmpty()
        val token = text.takeLastWhile { !it.isSpace() }
        // Opening punctuation isn't part of the word: ("hel → hel
        val word = token.characters().dropWhile { !it.isLetter() && !it.isNumber() && it !in Words.handleSigns }
        val next = after.orEmpty().takeCharacters(1)
        val insideWord = next.isLetter() || next.isNumber()
        isWord = !insideWord && (if (word.isEmpty()) token.isEmpty() else word.all(Words::isPartOfWord))
        partial = if (isWord) Words.plain(word.joinToString("")) else ""
        previous = Words.last(text.dropLast(token.length))
    }
}

/** How text splits into words, for suggestions and learning. */
internal object Words {
    val handleSigns = setOf("@", "#", "/")
    private val sentenceEnds = setOf('.', '!', '?', '…', '।')

    fun isPartOfWord(character: String): Boolean = character.isLetter() || character == "'" || character == "\u2019"

    /** With straight apostrophes, as every word list here has them. */
    fun plain(word: String): String = word.replace('\u2019', '\'')

    /** [token] without the punctuation around it. Null when what is left isn't a plain word. */
    fun word(token: String): String? {
        val core = token.characters().dropWhile { !it.isLetter() && !it.isNumber() && it !in handleSigns }
            .dropLastWhile { !it.isLetter() && !it.isNumber() }
        return if (core.isNotEmpty() && core.all(::isPartOfWord)) core.joinToString("") else null
    }

    fun endsSentence(token: String): Boolean = token.lastOrNull() in sentenceEnds

    /** The last word of the sentence [text] is in the middle of, lowercased. */
    fun last(text: String): String? {
        val gap = text.takeLastWhile { it.isSpace() }
        if (gap.any { it.isNewline() }) return null
        val token = text.dropLast(gap.length).takeLastWhile { !it.isSpace() }
        if (endsSentence(token)) return null
        return word(token)?.let { plain(it).lowercase() }
    }
}
