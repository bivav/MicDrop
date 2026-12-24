package com.bivav.micdrop.core

import kotlin.math.abs
import kotlin.math.log2

/** What a spell checker says about the word being typed: [WordCompleter] here, Apple's on an iPhone. */
public data class SpellingHints(
    /** The word is in the dictionary. */
    val isKnown: Boolean = true,
    val corrections: List<String> = emptyList(),
    val completions: List<String> = emptyList(),
    /** Names that go on from it. */
    val names: List<String> = emptyList(),
)

/** Picks the three words to show, best first. */
public object SuggestionRanker {
    public const val LIMIT: Int = 3

    /** [lean]: which language the text before is in, from [OwnWords.lean]. */
    public fun suggestions(
        context: TypingContext,
        hints: SpellingHints,
        learned: LearnedWords,
        own: OwnWords? = null,
        lean: Float = 0f,
    ): List<String> = when {
        !context.isWord -> emptyList()
        context.partial.isEmpty() -> nextWords(context, learned)
        else -> Candidates(context, learned).apply { collect(hints, own, lean.toDouble()) }.best()
    }

    /** The word being typed. */
    private class Candidates(private val context: TypingContext, private val learned: LearnedWords) {
        private class Candidate(val text: String, val score: Double)

        private val typed = context.partial.lowercase()
        private val found = HashMap<String, Candidate>()

        fun best(): List<String> = found.values
            .sortedWith(compareByDescending<Candidate> { it.score }.thenBy { it.text }).take(LIMIT)
            .map { matchCase(context.partial, it.text) }

        private fun add(word: String, base: Double, writtenAs: String? = null) {
            if (writtenAs == null && isUnit(word)) return
            val key = Words.plain(word).lowercase()
            val score = base + familiarity(key)
            val old = found[key]
            if (old != null && score <= old.score) return
            val text = writtenAs ?: learned.text(key) ?: if (word == key) CommonWords.written(key) else word
            found[key] = Candidate(text, score)
        }

        /** The more letters are still missing, the bigger the leap. */
        private fun leap(word: String) = 0.08 * (word.length - typed.length)

        fun collect(hints: SpellingHints, own: OwnWords?, lean: Double) {
            val trusted = hints.isKnown || learned.uses(typed) >= LearnedWords.MIN_USES_WHEN_UNKNOWN
            if (trusted && (typed.length > 1 || typed == "i" || typed == "a")) add(typed, 2.6)
            CommonWords.contractions[typed]?.let { add(it, if (typed in CommonWords.ambiguousContractions) 2.0 else 5.0) }

            hints.completions.take(12).forEachIndexed { i, word ->
                // "tomorrow's" only once the apostrophe is typed.
                val possessive = if (word.endsWith("'s") && "'" !in typed) 1.5 else 0.0
                add(word, 2.4 - 0.12 * i - leap(word) - possessive)
            }
            for (word in learned.completions(typed)) add(word, 2.4 - leap(word) + if (own?.contains(word) == true) 1.2 * lean else 0.0)
            for (word in CommonWords.rank.keys) if (word.length > typed.length && word.startsWith(typed)) add(word, 2.1 - leap(word))
            for (name in hints.names) add(name, 2.8 - leap(name), writtenAs = name)

            // After a few letters it is more likely an unfinished word than a mistyped one.
            val early = if (typed.length < 5) 0.5 else 0.0
            if (typed.length > 1) {
                hints.corrections.take(8).forEachIndexed { i, word ->
                    val distance = if (" " in word) Double.POSITIVE_INFINITY else TypoDistance.between(typed, word.lowercase())
                    // Only an apostrophe or a capital apart (dont, im): surely what was meant.
                    val base = if (distance < 0.2 && word.length > 2) 5.0 else 3 - early
                    if (distance < 2.2) add(word, base - 0.1 * i - 1.2 * distance)
                }
            }
            if (!trusted && typed.length > 2) {
                for (word in CommonWords.rank.keys) {
                    if (abs(word.length - typed.length) > 2) continue
                    val distance = TypoDistance.between(typed, word, limit = 1.3)
                    if (distance <= 1.3) add(word, (if (distance < 0.2) 5.0 else 2.4 - early) - 1.2 * distance)
                }
            }
        }

        /** How much this user, and people in general, use the word (here, and at all). */
        private fun familiarity(word: String): Double {
            var score = 1.5 * CommonWords.commonness(word)
            score += minOf(1.6, 0.4 * log2(1.0 + learned.uses(word)))
            score += minOf(2.4, 0.8 * log2(1.0 + learned.uses(word, context.previous)))
            val place = context.previous?.let { CommonWords.following[it] }?.indexOf(word) ?: -1
            if (place >= 0) score += 1.2 - 0.1 * place
            return score
        }
    }

    /** kA, mV, pH: in dictionaries, but not what anyone is writing. */
    private fun isUnit(word: String) = word.length < 4 && word.first().isLowerCase() && word.any { it.isUpperCase() }

    private fun matchCase(typed: String, word: String): String {
        val letters = typed.filter { it.isLetter() }
        if (letters.firstOrNull()?.isUpperCase() != true) return word
        return if (letters.length > 1 && letters.all { it.isUpperCase() }) word.uppercase() else capitalized(word)
    }

    /** iPhone keeps its own capitals. */
    private fun capitalized(word: String) =
        if (word.any { it.isUpperCase() }) word else word.replaceFirstChar { it.uppercase() }

    private fun nextWords(context: TypingContext, learned: LearnedWords): List<String> {
        val words = LinkedHashMap<String, String>()
        fun add(more: List<String>) {
            for (word in more) {
                val key = word.lowercase()
                if (words.size < LIMIT && key !in words) words[key] = learned.text(key) ?: CommonWords.written(word)
            }
        }
        val previous = context.previous
        if (previous == null) {
            add(CommonWords.starters)
            return words.values.map(::capitalized)
        }
        // The user's own habits first, but keep a place for the usual next word until they are well established.
        val own = learned.next(previous)
        add(own.filter { learned.uses(it, previous) >= LearnedWords.MIN_USES_WHEN_UNKNOWN })
        add(CommonWords.following[previous].orEmpty())
        add(own.filter { learned.uses(it) >= LearnedWords.MIN_USES_WHEN_UNKNOWN })
        add(CommonWords.anywhere.filter { it != previous })
        return words.values.toList()
    }
}
