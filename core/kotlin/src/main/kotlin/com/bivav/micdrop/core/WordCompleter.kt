package com.bivav.micdrop.core

import kotlin.math.abs

/**
 * Completions and typo fixes from the 50,000-word list, for phones without a spell checker of their own. Looks through
 * thousands of words, so it belongs on a background thread.
 */
public class WordCompleter(private val list: SwipeWords) {
    /** [typed] is the word being typed. */
    public fun hints(typed: String): SpellingHints {
        val word = typed.lowercase()
        val first = word.firstOrNull()
        if (first == null || word.any { it !in 'a'..'z' && it != '\'' }) return SpellingHints(isKnown = false)
        val known = list.commonness(word)
        // A word in the list isn't checked for typos, unless it is so rare that it is likely one (teh, a surname).
        val isKnown = known != null && known >= RARE
        return SpellingHints(
            isKnown = isKnown,
            corrections = if (isKnown || word.length < 2) emptyList() else corrections(word),
            completions = completions(word),
        )
    }

    private class Found(val word: Int, val cost: Double)

    private fun completions(typed: String): List<String> {
        val found = ArrayList<Found>()
        val first = typed.first()
        if (first !in 'a'..'z') return emptyList()
        for (last in 0 until 26) {
            for (word in list.group(first - 'a', last)) {
                val commonness = list.commonness(word)
                if (commonness < RARE) break // most common first
                if (list.length(word) > typed.length && startsWith(word, typed)) {
                    // Each letter still missing makes it a little less likely.
                    found += Found(word, 3.0 * (list.length(word) - typed.length) - commonness)
                }
            }
        }
        return best(found)
    }

    private fun startsWith(word: Int, prefix: String): Boolean {
        var i = 0
        list.forEachByte(word) {
            if (i == prefix.length) return true
            if (it or 0x20 != prefix[i++].code or 0x20) return false
        }
        return i == prefix.length
    }

    /** Words within one likely slip, or two for a long word. */
    private fun corrections(typed: String): List<String> {
        val limit = if (typed.length < 8) 1.2 else 2.0
        val found = ArrayList<Found>()
        // The first letter is almost always right, next to the right one, or swapped with the second.
        val firsts = ('a'..'z').filter { it == typed[0] || it == typed.getOrNull(1) || TypoDistance.areNeighbours(it, typed[0]) }
        for (first in firsts) {
            for (last in 0 until 26) {
                for (word in list.group(first - 'a', last)) {
                    val commonness = list.commonness(word)
                    if (commonness < RARE) break
                    if (abs(list.length(word) - typed.length) > 2) continue
                    val distance = TypoDistance.between(typed, list.text(word).lowercase(), limit)
                    if (distance <= limit) found += Found(word, 120 * distance - commonness)
                }
            }
        }
        return best(found)
    }

    private fun best(found: List<Found>) = found.sortedBy { it.cost }.take(LIMIT).map { list.text(it.word) }

    private companion object {
        const val LIMIT = 12

        /** The list's commonness goes from 1 to 255. Below this are surnames, abbreviations and the like. */
        const val RARE = 60f
    }
}
