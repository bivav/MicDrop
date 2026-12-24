package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.CommonWordsData

/**
 * Everyday chat English, written by hand for this app: which words are common, and what tends to follow what. Good
 * enough to start with; what the user types soon counts for more. The words are in `shared/data`.
 */
internal object CommonWords {
    /** Lowercased word → place in the list, 0 the most common. */
    val rank: Map<String, Int> = CommonWordsData.words.tokens().distinct().withIndex().associate { it.value to it.index }

    val following: Map<String, List<String>> = CommonWordsData.pairs.lines().filter { ":" in it }
        .groupBy({ it.substringBefore(":").trim() }, { it.substringAfter(":").tokens() })
        .mapValues { it.value.flatten().distinct() }

    /** dont → don't, for every word above with an apostrophe. */
    val contractions: Map<String, String> = rank.keys.filter { "'" in it }.associateBy { it.replace("'", "") }

    /** Without the apostrophe these are everyday words too, so the contraction is only a second guess. */
    val ambiguousContractions: Set<String> = CommonWordsData.ambiguousContractions.toSet()

    /** What to offer at the start of a sentence, and after a word nothing is known about. */
    val starters: List<String> = CommonWordsData.starters
    val anywhere: List<String> = CommonWordsData.anywhere

    private val properNames = CommonWordsData.names.associateBy { it.lowercase() }

    /** 1 for the most common word down to 0 for one not in the list. */
    fun commonness(word: String): Double = rank[word]?.let { 1 - 0.8 * it / rank.size } ?: 0.0

    /** Always written this way. */
    fun written(word: String): String =
        if (word == "i" || word.startsWith("i'")) "I" + word.drop(1) else properNames[word] ?: word
}
