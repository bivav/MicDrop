package com.bivav.micdrop.core

import java.text.Normalizer

/**
 * English words that were heard in Nepali letters. The AI only says how those are spelled ("रिडिजाइन = redesign"), and each has to
 * sound like what was heard. So a word is never replaced by another one that means the same.
 */
internal object HeardEnglish {
    private val WORD = Regex("[\\u0900-\\u0963\\u0970-\\u097F]+")
    private val AROUND = " \t\"'`“”‘’.,".toSet()

    /** Whether there is a word that the rules don't know. */
    fun isIn(text: String): Boolean = words(normal(text)).any { !Nepali.knows(it) }

    /** The text with the English words of [answer] in it, one on each line. What isn't good is left out. */
    fun write(answer: String, text: String): String {
        val spelled = HashMap<String, String>()
        for (line in answer.lines().filter { '=' in it }) {
            val heard = words(normal(line.substringBefore('=')))
            val english = line.substringAfter('=').trim { it in AROUND }
            val parts = if (heard.size == 1) listOf(english) else english.split(" ").filter { it.isNotEmpty() }
            if (parts.size != heard.size) continue
            for ((word, part) in heard.zip(parts)) if (!Nepali.knows(word) && isSame(part, word)) spelled[word] = part
        }
        return Normalizer.normalize(WORD.replace(normal(text)) { spelled[it.value] ?: it.value }, Normalizer.Form.NFC)
    }

    private fun words(text: String) = WORD.findAll(text).map { it.value }.toList()

    private fun normal(text: String) = Normalizer.normalize(text, Normalizer.Form.NFD).filterNot { it == '\u200C' || it == '\u200D' }

    /** In English letters, no more than an ending longer, and with the same sound: see [isAlike]. */
    private fun isSame(english: String, heard: String): Boolean {
        val parts = english.split(" ").filter { it.isNotEmpty() }
        if (parts.size !in 1..3 || !english.all { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it in " -'" }) return false
        // "enough", but "high". And व is what both "v" and "w" are written with.
        val written = listOf("f", "").map { spoken(english, it) }
        val said = listOf(heard, heard.replace('व', 'भ'), heard.replace('व', 'य')).map(Nepali::spell)
        return written.any { one -> said.any { isAlike(one, it) } }
    }

    /** They begin with the same sound, and at most one consonant in three differs. Without any consonant, their first letter counts. */
    private fun isAlike(english: String, heard: String): Boolean {
        val a = sounds(english)
        val b = sounds(heard)
        if (a.isEmpty() && b.isEmpty()) return start(english) == start(heard)
        return a.firstOrNull() == b.firstOrNull() && distance(a, b) <= (maxOf(a.size, b.size) - 1) / 2
    }

    private fun start(word: String) = word.firstOrNull()?.let { if (it in "hwy") it else 'a' }

    /** An English word without the letters that nobody says: "talk", "could", "knife". */
    private fun spoken(word: String, gh: String) =
        SILENT.fold(word.lowercase()) { said, (letters, sound) -> said.replace(letters, sound) }.replace(INNER_GH, gh)

    private val INNER_GH = Regex("\\Bgh")
    private val SILENT = listOf(
        "\\bkn" to "n", "\\bps" to "s", "\\bwho" to "ho", "mb\\b" to "m", "ng\\b" to "n", "tch" to "ch", "dge" to "j", "edu" to "eju",
        "[ts]ion" to "shn", "ould" to "ud", "alk" to "ak", "al([fm])\\b" to "a$1",
    ).map { (letters, sound) -> Regex(letters) to sound }

    private val GROUPS = listOf("bfpv", "cgjkqsxz", "dt", "l", "m", "n", "r")

    /** Consonants that are written for the same sound are one: "c" and "k", "d" and "t". Vowels, "h", "w" and "y" are left out. */
    private fun sounds(word: String): List<Int> = buildList {
        var last = -1
        for (letter in word) {
            val sound = GROUPS.indexOfFirst { letter in it }
            if (sound >= 0 && sound != last) add(sound)
            last = sound
        }
    }

    private fun distance(a: List<Int>, b: List<Int>): Int {
        val row = IntArray(b.size + 1) { it }
        for ((i, one) in a.withIndex()) {
            var before = row[0]
            row[0] = i + 1
            for ((j, other) in b.withIndex()) {
                val changed = before + if (one == other) 0 else 1
                before = row[j + 1]
                row[j + 1] = minOf(changed, before + 1, row[j] + 1)
            }
        }
        return row[b.size]
    }
}
