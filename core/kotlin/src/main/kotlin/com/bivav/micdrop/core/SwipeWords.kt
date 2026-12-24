package com.bivav.micdrop.core

import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * The words a swipe can become, with how common each is: `shared/data/swipe-words.bin`, made by
 * `tools/swipe/build-words.py`. Give it a memory-mapped file, so its pages don't count as the keyboard's memory.
 *
 * Little-endian: "SWL1" · word count · where each (first letter, last letter) group starts · where each word's text
 * starts · commonness (1 byte each) · the texts. Groups list their most common words first.
 */
public class SwipeWords private constructor(private val bytes: ByteBuffer, public val count: Int) {
    private val textStarts = HEADER + 4 * (GROUPS + 1)
    private val commonnesses = textStarts + 4 * (count + 1)
    private val texts = commonnesses + count

    /** The words from letter [first] to letter [last] (0 = a … 25 = z). */
    internal fun group(first: Int, last: Int): IntRange {
        val at = HEADER + 4 * (first * 26 + last)
        return bytes.getInt(at) until bytes.getInt(at + 4)
    }

    /** 1…255, on a log scale. */
    internal fun commonness(word: Int): Float = (bytes.get(commonnesses + word).toInt() and 0xFF).toFloat()

    internal fun length(word: Int): Int = bytes.getInt(textStarts + 4 * word + 4) - bytes.getInt(textStarts + 4 * word)

    /** Calls [use] with each byte of a word. */
    internal inline fun forEachByte(word: Int, use: (Int) -> Unit) {
        val start = texts + bytes.getInt(textStarts + 4 * word)
        for (i in start until start + length(word)) use(bytes.get(i).toInt())
    }

    public fun text(word: Int): String {
        val out = ByteArray(length(word))
        var i = 0
        forEachByte(word) { out[i++] = it.toByte() }
        return String(out, Charsets.UTF_8)
    }

    /** How common a lowercased word is (1…255). Null when the list doesn't have it. */
    internal fun commonness(word: String): Float? = find(word)?.let(::commonness)

    /** A lowercased word with its usual capitals. Null when the list doesn't have it. */
    internal fun written(word: String): String? = find(word)?.let(::text)

    private fun find(word: String): Int? {
        val first = word.firstOrNull() ?: return null
        val last = word.last()
        if (first !in 'a'..'z' || last !in 'a'..'z') return null
        return group(first - 'a', last - 'a').firstOrNull { matches(it, word) }
    }

    private fun matches(index: Int, word: String): Boolean {
        if (length(index) != word.length) return false
        var i = 0
        forEachByte(index) { if (it or 0x20 != word[i++].code or 0x20) return false }
        return true
    }

    public companion object {
        private const val GROUPS = 26 * 26
        private const val HEADER = 8

        /** Null when it isn't such a file. */
        public fun read(file: ByteBuffer): SwipeWords? {
            val bytes = file.duplicate().order(ByteOrder.LITTLE_ENDIAN)
            val size = bytes.limit()
            if (size <= HEADER || "SWL1".indices.any { bytes.get(it).toInt() != "SWL1"[it].code }) return null
            val count = bytes.getInt(4)
            val texts = HEADER + 4L * (GROUPS + 1) + 4L * (count.toLong() + 1) + count
            if (count < 0 || size < texts) return null
            val textLength = bytes.getInt((texts - count - 4).toInt())
            return if (size.toLong() == texts + textLength) SwipeWords(bytes, count) else null
        }
    }
}
