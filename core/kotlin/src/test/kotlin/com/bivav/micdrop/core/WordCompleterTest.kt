package com.bivav.micdrop.core

import kotlin.system.measureNanoTime
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class WordCompleterTest {
    private val completer = WordCompleter(wordList)
    private fun shown(typed: String) =
        SuggestionRanker.suggestions(TypingContext("I said $typed"), completer.hints(typed), LearnedWords()).map { it.lowercase() }

    @Test fun finishesWords() {
        for ((typed, word) in listOf("tomor" to "tomorrow", "birthd" to "birthday", "restau" to "restaurant", "Beauti" to "beautiful",
            "congrat" to "congratulations", "appoint" to "appointment")) assertContains(shown(typed), word)
    }

    @Test fun fixesTypos() {
        for ((typed, word) in listOf("teh" to "the", "helo" to "hello", "recieve" to "receive", "tommorow" to "tomorrow",
            "becuase" to "because", "wierd" to "weird", "definately" to "definitely", "restarant" to "restaurant",
            "dont" to "don't", "accomodate" to "accommodate")) assertContains(shown(typed), word)
    }

    @Test fun leavesGoodWordsAlone() {
        for (word in listOf("hello", "their", "lunch", "accommodation", "kathmandu")) {
            assertTrue(completer.hints(word).isKnown, word)
            assertEquals(word, shown(word).first())
        }
        assertFalse(completer.hints("qzxv").isKnown)
    }

    @Test fun oddInputGivesNothing() {
        for (typed in listOf("", "'", "नेपाल", "ab1", "é", "x".repeat(200))) {
            val hints = completer.hints(typed)
            assertTrue(hints.completions.isEmpty() && hints.corrections.isEmpty(), typed)
        }
    }

    /** It runs after every letter. A phone is several times slower than this computer. */
    @Test fun isQuick() {
        val typed = listOf("s", "helo", "accomodate", "commuincation")
        repeat(20) { typed.forEach(completer::hints) }
        for (word in typed) assertTrue((1..5).minOf { measureNanoTime { completer.hints(word) } } < 15_000_000, word)
    }
}
