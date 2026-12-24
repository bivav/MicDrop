package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.EmojiData
import java.text.Normalizer

/**
 * Finds emoji by what people call them, from their names (`shared/data/emoji-names.txt`) and
 * `shared/data/emoji-keywords.txt`.
 *
 * The index is a sorted word list, so a query costs a binary search per word. It takes a moment to build: the keyboard
 * makes one when search opens and drops it when search closes. [isKnown]: whether the phone can draw an emoji.
 */
public class EmojiSearch(private val isKnown: (String) -> Boolean = { true }) {
    /**
     * One emoji a word leads to. [isMain]: the word is what this emoji is called ("cat" for 🐱) rather than one word
     * among others in its name. [place]: position in its keyword row, where the best emoji comes first. Names count as
     * second place, so the row decides what leads.
     */
    private class Match(val emoji: Int, val place: Int, val isMain: Boolean)

    /** Every known emoji, in catalogue order. */
    private val emoji = EmojiCategory.entries.flatMap { it.emoji }.filter(isKnown)

    /** Without tones and selectors → position in [emoji]. */
    private val positions = emoji.withIndex().associate { plain(it.value) to it.index }

    /** Sorted. `words[i]` leads to `matches[i]`. */
    private val words: List<String>
    private val matches: List<List<Match>>

    init {
        val index = HashMap<String, MutableList<Match>>()
        fun add(term: List<String>, position: Int, place: Int) {
            val telling = term.filter { it !in generic && it !in fillers }
            for (word in term) {
                if (term.size > 1 && word in fillers) continue
                val isMain = term.size == 1 || telling == listOf(word)
                index.getOrPut(word, ::ArrayList) += Match(position, minOf(place, 100), isMain)
            }
        }
        for (row in EmojiData.names.lines()) {
            val parts = row.tokens()
            positions[plain(parts[0])]?.let { add(parts.drop(1), it, place = 1) }
        }
        val families = emoji.indices.groupBy { family(emoji[it]) }
        for (row in EmojiData.keywords.lines()) {
            val terms = row.substringBefore(":").split(",").map(::words)
            row.substringAfter(":").tokens().forEachIndexed { place, e ->
                for (position in families[family(e)].orEmpty()) for (term in terms) add(term, position, place)
            }
        }
        words = index.keys.sorted()
        matches = words.map(index::getValue)
    }

    /**
     * Emoji (without skin tones) for which every word of [query] begins one of their words, best first. Recently used
     * ones win between equals. With nothing to search for: [recents] as they are, or common emoji.
     */
    public fun results(query: String, recents: List<String> = emptyList()): List<String> {
        val typed = words(query)
        if (typed.isEmpty()) return suggestions(recents, isKnown)
        val telling = typed.filter { it !in fillers }
        val found = find(telling.ifEmpty { typed }, recents)
        // "statue o" on the way to "statue of liberty".
        if (found.isEmpty() && telling.size > 1 && fillers.any { it.startsWith(typed.last()) }) {
            return find(telling.dropLast(1), recents)
        }
        return found
    }

    private fun find(query: List<String>, recents: List<String>): List<String> {
        val costs = IntArray(emoji.size)
        for (word in query.take(8)) {
            val own = costs(word)
            for (i in costs.indices) costs[i] = if (costs[i] == NO_MATCH || own[i] == NO_MATCH) NO_MATCH else costs[i] + own[i]
        }
        val recency = HashMap<Int, Int>()
        recents.forEachIndexed { i, e -> positions[plain(e)]?.let { recency.putIfAbsent(it, i) } }
        // Kind of match, then recently used, then place in the keyword row, then catalogue order.
        return costs.indices.filter { costs[it] != NO_MATCH }
            .sortedWith(compareBy({ costs[it] / KIND_STEP }, { recency[it] ?: Int.MAX_VALUE }, { costs[it] % KIND_STEP }))
            .take(MAX_RESULTS).map { emoji[it] }
    }

    /** How well one word of the query fits each emoji: whole word before a beginning, then main before incidental. */
    private fun costs(query: String): IntArray {
        val costs = IntArray(emoji.size) { NO_MATCH }
        fun add(word: Int, isWhole: Boolean) {
            for (match in matches[word]) {
                val kind = (if (isWhole) 0 else 2) + if (match.isMain) 0 else 1
                costs[match.emoji] = minOf(costs[match.emoji], kind * KIND_STEP + match.place)
            }
        }
        var i = words.binarySearch(query).let { if (it < 0) -it - 1 else it }
        while (i < words.size && words[i].startsWith(query)) {
            add(i, isWhole = words[i] == query)
            i++
        }
        // "dragons" also means "dragon".
        if (query.length > 3 && query.endsWith("s") && !query.endsWith("ss")) {
            val singular = words.binarySearch(query.dropLast(1))
            if (singular >= 0) add(singular, isWhole = true)
        }
        return costs
    }

    public companion object {
        public const val MAX_RESULTS: Int = 60
        private const val NO_MATCH = Int.MAX_VALUE

        /** More than eight words' places can add up to. */
        private const val KIND_STEP = 1000

        /** Shown before anything is typed. Needs no index. */
        public fun suggestions(recents: List<String>, isKnown: (String) -> Boolean = { true }): List<String> =
            recents.filter { it.isNotEmpty() && isKnown(it) }.ifEmpty { common.filter(isKnown) }

        /** Left out of names and queries, unless there is nothing else: "cup of tea" is about a cup and tea. */
        private val fillers = setOf("a", "an", "and", "for", "i", "in", "is", "my", "of", "on", "so", "the", "to", "with", "you")

        /** Can be searched for, but don't make a name any longer: "cat face" is still the main cat. */
        private val generic = setOf("face", "flag", "sign", "squared", "symbol")

        private val accents = Regex("\\p{Mn}")

        /** Lowercased and without accents. "man's" is one word, "heart-shaped" two. */
        internal fun words(text: String): List<String> {
            val plain = Normalizer.normalize(text.lowercase(), Normalizer.Form.NFD).replace(accents, "")
            return plain.filter { it != '\'' && it != '’' }.splitWhere { !it.isLetterOrDigit() }
        }

        /** Without skin tones and emoji-style selectors, which vary between ways of writing the same emoji. */
        private fun plain(emoji: String): String = String.fromCodePoints(emoji.codePoints().toArray()
            .filter { it != 0xFE0F && it !in 0x1F3FB..0x1F3FF })

        /** The same for the versions of one emoji: any gender, facing either way. */
        private fun family(emoji: String): String {
            val points = plain(emoji).codePoints().toArray().toMutableList()
            while (points.size > 2 && points.last() in listOf(0x2640, 0x2642, 0x27A1)) repeat(2) { points.removeAt(points.size - 1) }
            // A person and what they work with or look like.
            if (points.size == 3 && points[0] in 0x1F468..0x1F469 && points[1] == 0x200D) points[0] = 0x1F9D1
            return String.fromCodePoints(points)
        }

        private fun String.Companion.fromCodePoints(points: List<Int>): String =
            StringBuilder().apply { points.forEach(::appendCodePoint) }.toString()

        private val common = ("😂 ❤️ 🤣 👍 😭 🙏 😘 🥰 😍 😊 🎉 😁 💕 🥺 😅 🔥 ☺️ 🤦 🤷 🙄 " +
            "😆 🤗 😉 🎂 🤔 👏 🙂 😳 🥳 😎 👌 💜 😔 💪 ✨ 👀 😴 🙈 💯 👋").tokens()
    }
}
