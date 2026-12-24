package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.LetterPairs
import kotlin.math.abs
import kotlin.math.ln

/**
 * Decides which key a tap meant. Well inside a key it is always that key. Near an edge or in a gap it goes to the
 * likelier key nearby, judged by distance and by the letter typed before (after "th", between e and r is an e).
 */
public object KeyTargeting {
    /** The protected middle of each key starts this far in from every side, as a part of its size. */
    private const val CORE_INSET = 0.2f

    /** How much the letters before count against distance. */
    private const val LANGUAGE_WEIGHT = 0.6

    /** How far taps spread around the key they meant, in key sizes. */
    private const val SIGMA = 0.55

    /**
     * The key under [point], else the nearest one, so no tap is lost.
     * [characters]: what each key types, lowercased; null for space, shift and so on, which are never guessed.
     */
    public fun index(point: Point, rects: List<Rect>, characters: List<String?>, previous: String?): Int? {
        val hit = nearest(point, rects) ?: return null
        val typed = characters.getOrNull(hit) ?: return hit
        val rect = rects[hit]
        val dx = rect.width * CORE_INSET
        val dy = rect.height * CORE_INSET
        if (Rect(rect.left + dx, rect.top + dy, rect.width - 2 * dx, rect.height - 2 * dy).contains(point)) return hit
        var best = hit
        var bestScore = score(point, rect, typed, previous)
        for (i in rects.indices) {
            val character = characters.getOrNull(i)
            if (i == hit || character == null) continue
            // Neighbours only: the middle of the key within about one key of the tap.
            if (abs(point.x - rects[i].centerX) > 1.2f * maxOf(1f, rects[i].width)) continue
            if (abs(point.y - rects[i].centerY) > 1.2f * maxOf(1f, rects[i].height)) continue
            val score = score(point, rects[i], character, previous)
            if (score > bestScore) {
                best = i
                bestScore = score
            }
        }
        return best
    }

    public fun nearest(point: Point, rects: List<Rect>): Int? {
        val hit = rects.indexOfFirst { it.contains(point) }
        if (hit >= 0) return hit
        return rects.indices.minByOrNull { i ->
            val dx = maxOf(rects[i].left - point.x, 0f, point.x - rects[i].right)
            val dy = maxOf(rects[i].top - point.y, 0f, point.y - rects[i].bottom)
            dx * dx + dy * dy
        }
    }

    private fun score(point: Point, rect: Rect, character: String, previous: String?): Double {
        val dx = ((point.x - rect.centerX) / maxOf(1f, rect.width)).toDouble()
        val dy = ((point.y - rect.centerY) / maxOf(1f, rect.height)).toDouble()
        return -(dx * dx + dy * dy) / (2 * SIGMA * SIGMA) + LANGUAGE_WEIGHT * LetterModel.logProbability(character, previous)
    }
}

/**
 * How likely each letter is after the one before: letter pairs of English with romanized Nepali and Hindi
 * (`shared/data/letter-pairs.json`).
 */
public object LetterModel {
    private val table: Array<DoubleArray> = Array(LetterPairs.counts.size) { row ->
        val counts = LetterPairs.counts[row]
        val total = counts.sumOf { it.toLong() } + counts.size
        DoubleArray(counts.size) { ln((counts[it] + 1.0) / total) }
    }

    /** ln P([next] | [previous]). A null [previous], a space, punctuation or another script means the start of a word. */
    public fun logProbability(next: String, previous: String?): Double {
        val before = previous?.lowercase()
        if (isDigit(next)) {
            // Digits: likely after a digit, rare in the middle of a word.
            return ln(if (before != null && isDigit(before)) 0.5 else if (letterIndex(before) >= 0) 0.002 else 0.03)
        }
        val letter = letterIndex(next)
        return if (letter < 0) ln(0.001) else table[letterIndex(before) + 1][letter]
    }

    private fun isDigit(character: String) = character.length == 1 && character[0] in '0'..'9'

    /** 0…25, or -1 when it isn't a plain letter. */
    private fun letterIndex(character: String?) = if (character?.length == 1 && character[0] in 'a'..'z') character[0] - 'a' else -1
}
