package com.bivav.micdrop.core

import kotlin.math.abs

/**
 * How likely a finger was to turn one word into another: about 0.5 for a neighbouring key, 1 or more for a slip that
 * doesn't happen by accident.
 */
internal object TypoDistance {
    private val rows = listOf("qwertyuiop" to 0.0, "asdfghjkl" to 0.5, "zxcvbnm" to 1.5)
    private val row = IntArray(26)
    private val column = DoubleArray(26)

    init {
        rows.forEachIndexed { y, (letters, inset) ->
            letters.forEachIndexed { x, c ->
                row[c - 'a'] = y
                column[c - 'a'] = x + inset
            }
        }
    }

    fun areNeighbours(a: Char, b: Char): Boolean = a != b && a in 'a'..'z' && b in 'a'..'z' &&
        abs(column[a - 'a'] - column[b - 'a']) <= 1 && abs(row[a - 'a'] - row[b - 'a']) <= 1

    /** Both lowercased. Infinite past [limit]. */
    fun between(typed: String, meant: String, limit: Double = 3.0): Double {
        if (typed.isEmpty() || meant.isEmpty() || abs(typed.length - meant.length) * 0.4 > limit) return Double.POSITIVE_INFINITY
        var older = DoubleArray(meant.length + 1)
        var previous = DoubleArray(meant.length + 1)
        var now = DoubleArray(meant.length + 1)
        for (j in 1..meant.length) previous[j] = previous[j - 1] + missing(meant[j - 1], null)
        for (i in 1..typed.length) {
            val x = typed[i - 1]
            now[0] = previous[0] + 0.8
            var least = now[0]
            for (j in 1..meant.length) {
                val y = meant[j - 1]
                val swap = if (x == y) 0.0 else (if (areNeighbours(x, y)) 0.5 else 1.1) + if (i == 1 && j == 1) 0.3 else 0.0
                var best = previous[j - 1] + swap
                best = minOf(best, now[j - 1] + missing(y, meant.getOrNull(j - 2))) // left out
                best = minOf(best, previous[j] + if (i > 1 && typed[i - 2] == x) 0.4 else 0.8) // typed twice, or by accident
                if (i > 1 && j > 1 && x == meant[j - 2] && typed[i - 2] == y && x != y) best = minOf(best, older[j - 2] + 0.4) // swapped
                now[j] = best
                least = minOf(least, best)
            }
            if (least > limit) return Double.POSITIVE_INFINITY
            val spare = older
            older = previous
            previous = now
            now = spare
        }
        return if (previous[meant.length] > limit) Double.POSITIVE_INFINITY else previous[meant.length]
    }

    private fun missing(c: Char, previous: Char?) = if (c == '\'') 0.05 else if (c == previous) 0.4 else 0.8
}
