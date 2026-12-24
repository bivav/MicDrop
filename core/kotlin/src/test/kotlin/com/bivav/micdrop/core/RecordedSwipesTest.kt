package com.bivav.micdrop.core

import java.io.File
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertTrue
import kotlinx.serialization.Serializable
import org.junit.Assume.assumeTrue

/** Thousands of recorded swipes with the Swift core's guesses. Only run by `tools/swipe/compare`. */
class RecordedSwipesTest {
    @Serializable
    private class Line(
        val path: List<List<Float>>, val times: List<Double>, val rowHeight: Float,
        val before: String? = null, val words: List<String>, val costs: List<Float>,
    )

    @Test fun guessesTheSameWords() {
        val folder = System.getProperty("swipes")
        assumeTrue(folder != null)
        val learned = LearnedWords()
        val own = OwnWords(learned, wordList)
        val wrong = File(folder!!).listFiles()!!.flatMap { file ->
            val lines = file.readLines()
            assertTrue(lines.size > 1000)
            lines.parallelStream().map { text ->
                val line = JsonFile.json.decodeFromString<Line>(text)
                val bonus = line.before?.let { familiarity(TypingContext(it).previous, learned, own, own.lean(it)) }
                val guesses = SwipeDecoder(wordList, SwipeLayout.qwerty(line.rowHeight))
                    .guesses(line.path.map { Point(it[0], it[1]) }, line.times, bonus = bonus)
                val same = guesses.map { it.word } == line.words && guesses.zip(line.costs).all { (a, b) -> abs(a.cost - b) < 0.01f }
                if (same) null else "${line.words} ${line.costs}\n  Kotlin $guesses"
            }.toList().filterNotNull()
        }
        assertTrue(wrong.isEmpty(), "${wrong.size} differ:\n" + wrong.take(20).joinToString("\n"))
    }
}
