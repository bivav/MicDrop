package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.DevanagariData
import java.text.Normalizer

/**
 * Hindi letters to English ones the way people text: "मैं नहीं आ पाऊँगा" is "main nahi aa paunga". By rules, at once and without
 * the internet. Nepali has the same letters but its own rules: [Nepali].
 */
internal object Hinglish {
    private class Sound(var consonant: String = "", var vowel: String = "", var nasal: Boolean = false, var silent: Boolean = false)

    val consonants: Map<Char, String> = mapOf(
        'क' to "k", 'ख' to "kh", 'ग' to "g", 'घ' to "gh", 'ङ' to "n", 'च' to "ch", 'छ' to "chh", 'ज' to "j", 'झ' to "jh", 'ञ' to "n",
        'ट' to "t", 'ठ' to "th", 'ड' to "d", 'ढ' to "dh", 'ण' to "n", 'त' to "t", 'थ' to "th", 'द' to "d", 'ध' to "dh", 'न' to "n",
        'प' to "p", 'फ' to "ph", 'ब' to "b", 'भ' to "bh", 'म' to "m", 'य' to "y", 'र' to "r", 'ल' to "l", 'ळ' to "l", 'व' to "v",
        'श' to "sh", 'ष' to "sh", 'स' to "s", 'ह' to "h",
    )
    private val dotted = mapOf("j" to "z", "ph" to "f", "k" to "q")

    /** "A", "I" and "U" are the long ones, "@" the "a" that every consonant has by itself. */
    private val signs = mapOf(
        '\u093E' to "A", '\u093F' to "i", '\u0940' to "I", '\u0941' to "u", '\u0942' to "U", '\u0943' to "ri", '\u0947' to "e",
        '\u0948' to "ai", '\u094B' to "o", '\u094C' to "au", '\u0949' to "o", '\u0945' to "e", VIRAMA to "",
    )
    private val vowels = mapOf(
        'अ' to "a", 'आ' to "A", 'इ' to "i", 'ई' to "I", 'उ' to "u", 'ऊ' to "U", 'ऋ' to "ri", 'ए' to "e", 'ऐ' to "ai", 'ओ' to "o",
        'औ' to "au", 'ऑ' to "o", 'ऍ' to "e",
    )

    /** Where people write something else than what the rules give. */
    private val usual = Nepali.pairs(DevanagariData.hindiUsual)

    /** English words, for when they are heard in Hindi or Nepali letters. */
    val english: Map<String, String> = Nepali.pairs(DevanagariData.englishWords)

    fun knows(word: String): Boolean = word in usual || word in english

    fun write(text: String): String {
        class Part(val isWord: Boolean, val text: StringBuilder = StringBuilder())
        val parts = ArrayList<Part>()
        fun add(letter: Char, isWord: Boolean) {
            if (parts.lastOrNull()?.isWord != isWord) parts += Part(isWord)
            parts.last().text.append(letter)
        }
        for (letter in Normalizer.normalize(text, Normalizer.Form.NFD)) {
            when (letter) {
                '\u0964', '\u0965' -> add('.', false)
                in '\u0966'..'\u096F' -> add('0' + (letter - '\u0966'), false)
                in '\u0900'..'\u097F' -> add(letter, true)
                '\u200C', '\u200D' -> Unit
                else -> add(letter, false)
            }
        }
        val isNepali = Nepali.choose(parts.filter { it.isWord }.map { it.text.toString() })
        val written = parts.joinToString("") {
            val part = it.text.toString()
            if (!it.isWord) part else if (isNepali(part)) Nepali.spell(part) else spell(part)
        }
        return Normalizer.normalize(written, Normalizer.Form.NFC)
    }

    private fun spell(word: String): String {
        (usual[word] ?: english[word])?.let { return it }
        val sounds = sounds(word)
        val spoken = sounds.count { it.vowel.isNotEmpty() && !it.silent }
        val closed = sounds.lastOrNull()?.let { it.silent || it.vowel.isEmpty() || it.nasal } ?: false
        // One long vowel in a closed word: baat, theek, door
        val long = spoken == 1 && closed
        val result = StringBuilder()
        for ((i, sound) in sounds.withIndex()) {
            val isLast = i == sounds.lastIndex
            val before = if (i > 0 && sound.consonant.isEmpty()) sounds[i - 1].vowel else ""
            result.append(if (sound.consonant == "v" && i == 0 && (sound.vowel == "A" || sound.vowel == "o")) "w" else sound.consonant)
            if (sound.silent) continue
            result.append(
                when (sound.vowel) {
                    "@" -> "a"
                    "A" -> if (long || i == 0 && sound.consonant.isEmpty()) "aa" else "a"
                    "I" -> if (long) "ee" else if (before == "@") "yi" else "i"
                    "U" -> if (long) "oo" else "u"
                    "e" -> if (before in setOf("@", "A", "i", "I")) "ye" else if (isLast && sound.nasal) "ei" else "e"
                    else -> sound.vowel
                },
            )
            if (sound.nasal) result.append(if (!isLast && sounds[i + 1].consonant in setOf("p", "ph", "b", "bh", "m")) "m" else "n")
        }
        val written = result.toString().replace("chchh", "cch").replace("jn", "gy")
        return if (written.endsWith("chh")) written.dropLast(1) else written
    }

    private fun sounds(word: String): List<Sound> {
        val sounds = ArrayList<Sound>()
        for (letter in word) {
            val consonant = consonants[letter]
            val vowel = vowels[letter]
            val sign = signs[letter]
            val last = sounds.lastOrNull()
            when {
                consonant != null -> sounds += Sound(consonant, "@")
                vowel != null -> sounds += Sound(vowel = vowel)
                last == null -> Unit
                sign != null -> last.vowel = sign
                letter == '\u0902' || letter == '\u0901' -> last.nasal = true
                letter == NUKTA -> last.consonant = dotted[last.consonant] ?: last.consonant
            }
        }
        // The "a" that is written but not said: at the end, and between two others that are
        for (i in sounds.lastIndex downTo 1) {
            if (sounds[i].vowel != "@" || sounds[i].nasal) continue
            val isCluster = sounds[i - 1].vowel.isEmpty()
            val next = sounds.getOrNull(i + 1)
            sounds[i].silent = if (next == null) !(isCluster && sounds[i].consonant in setOf("y", "r", "v"))
            else !isCluster && next.consonant.isNotEmpty() && next.vowel.isNotEmpty() && !next.silent
        }
        return sounds
    }

    const val VIRAMA: Char = '\u094D'
    const val NUKTA: Char = '\u093C'
}
