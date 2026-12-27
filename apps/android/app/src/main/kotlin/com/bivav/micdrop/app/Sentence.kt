package com.bivav.micdrop.app

import androidx.compose.ui.geometry.Offset
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Strings

/** What each makes of the same words. */
internal val WritingStyle.example: String
    get() = when (this) {
        WritingStyle.RAW -> Strings.Home.exampleSaid
        WritingStyle.BALANCED -> Strings.Home.exampleBalanced
        WritingStyle.POLISH -> Strings.Home.examplePolish
    }

/** What someone says, and how each style writes it, word by word. */
internal object Sentence {
    /** [spot]: where it floats, for a word that a style leaves out. */
    class Word(val texts: Map<WritingStyle, String>, val orders: Map<WritingStyle, Int>, val spot: Int?)

    val words: List<Word> = run {
        val texts = mutableListOf<MutableMap<WritingStyle, String>>()
        val orders = mutableListOf<MutableMap<WritingStyle, Int>>()
        for (style in WritingStyle.entries) {
            style.example.split(" ").forEachIndexed { order, text ->
                val free = texts.indices.filter { style !in orders[it] }
                fun said(i: Int) = root(texts[i][WritingStyle.RAW].orEmpty())
                // “Can” and “can”, “yesterday” and “yesterday's” are the same word. “Could” takes the place of “can”
                val same = free.find { said(it) == root(text) } ?: free.find { said(it).firstOrNull() == root(text).firstOrNull() }
                if (same == null) {
                    texts += mutableMapOf(style to text)
                    orders += mutableMapOf(style to order)
                } else {
                    texts[same][style] = text
                    orders[same][style] = order
                }
            }
        }
        // First those that every other style leaves out: they get the best places.
        val left = texts.indices.filter { orders[it].size < WritingStyle.entries.size }.sortedBy { orders[it].size }
        texts.indices.map { Word(texts[it], orders[it], left.indexOf(it).takeIf { spot -> spot >= 0 }) }
    }

    private fun root(word: String) = word.lowercase().replace("'s", "").filter(Char::isLetter)
}

/** The middle of each word: beside each other in the middle of [wide], and a new line where one doesn't fit. [room]: the height for all. */
internal fun lines(widths: List<Float>, space: Float, high: Float, wide: Float, room: Float): List<Offset> {
    val lines = mutableListOf<MutableList<Float>>()
    var width = 0f
    for (word in widths) {
        if (lines.isNotEmpty() && width + space + word <= wide + 0.5f) {
            lines.last() += word
            width += space + word
        } else {
            lines += mutableListOf(word)
            width = word
        }
    }
    return lines.flatMapIndexed { row, line ->
        var x = (wide - line.sum() - space * (line.size - 1)) / 2
        val y = (room - high * lines.size) / 2 + (row + 0.5f) * high
        line.map { word -> Offset(x + word / 2, y).also { x += word + space } }
    }
}
