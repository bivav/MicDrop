package com.bivav.micdrop.core

/**
 * The learned words English doesn't have (romanized Nepali, say), and whether the text before the cursor is in that
 * language or in English. Keeps "kina" out of English sentences, and "kinda" out of Nepali ones.
 */
public class OwnWords(learned: LearnedWords, private val list: SwipeWords) {
    /** Lowercased. Names don't count: they fit either language. */
    private val words = learned.words.filter { (key, entry) ->
        entry.uses >= LearnedWords.MIN_USES_WHEN_UNKNOWN && entry.text.none { it.isUpperCase() } && key.length > 1 &&
            (list.commonness(key) ?: 0f) < COMMON_IN_ENGLISH
    }.keys

    public operator fun contains(word: String): Boolean = word in words

    /** -1 (surely English) … 1 (surely the user's other language). 0 when the text doesn't say. */
    public fun lean(before: String): Float {
        if (words.isEmpty()) return 0f
        var own = 0f
        var english = 0f
        for (token in before.takeLastCharacters(120).tokens().takeLast(REACH)) {
            val word = Words.word(token)?.let { Words.plain(it).lowercase() } ?: continue
            if (word.length < 2) continue
            val commonness = list.commonness(word)
            if (commonness == null) {
                if (word in words) own++
            } else if (commonness >= COMMON_IN_ENGLISH) {
                english++
            }
        }
        return (own - english) / (own + english + 1)
    }

    private companion object {
        /** Rarer words in the English list (la, ko, yo) don't say which language a sentence is in. */
        const val COMMON_IN_ENGLISH = 125f

        /** How many words back to look. */
        const val REACH = 5
    }
}
