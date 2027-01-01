package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.DevanagariData
import java.text.Normalizer

/**
 * Nepali letters to English ones the way people text: "हुन्छ, म भोलि आउँछु" is "huncha, ma bholi aauchu". It shares its letters with
 * Hindi, but not the rules: a verb keeps its last "a", छ is "ch", and "को" or "मा" is joined to the word before it.
 */
internal object Nepali {
    // Which language is it?

    /** Words and endings that only one of the two languages has. "के", "को" and "आज" are in both. */
    private val words = list(DevanagariData.nepaliWords).toSet()
    private val hindi = list(DevanagariData.hindiWords).toSet()
    private val endings = list(DevanagariData.nepaliEndings)

    /** Whether this one word can only be Nepali. */
    private fun isCertain(word: String): Boolean {
        if (word in words) return true
        if (word in hindi || word in Hinglish.english || word.endsWith("डियो")) return false // रेडियो
        return endings.any { word.endsWith(it) } || split(word)?.let { it.first in words || it.first in Hinglish.english } ?: false || // हामीले, अफिसमा
            word.endsWith("ेर") && word.length > 3 // गरेर, but not the Hindi देर
    }

    /**
     * Which of these words are Nepali: all of them or none, whichever language has more. When that can't be told, only those
     * that are certain.
     */
    fun choose(said: List<String>): (String) -> Boolean {
        val nepali = said.count(::isCertain)
        val others = said.count { it in hindi }
        return if (nepali == others) ::isCertain else { _ -> nepali > others }
    }

    private val neverEnglish = list(DevanagariData.neverEnglish).toSet()

    /** Whether the rules know this word, with or without an ending, or it has the ending of a Nepali verb. All others can be English. */
    fun knows(word: String): Boolean {
        fun isKnown(word: String) = word in words || word in hindi || word in neverEnglish || word in usual || Hinglish.knows(word)
        if (isKnown(word)) return true
        split(word)?.let { return isKnown(it.first) }
        return !word.endsWith("डियो") && endings.any { word.endsWith(it) } // स्टुडियो
    }

    // How it is written

    /** Where people write something else than what the rules give, and where the last "a" stays or goes against them. */
    private val usual = pairs(DevanagariData.nepaliUsual)

    /** Joined to a word. The word before them ends as if it stood alone: घर is "ghar", so घरमा is "gharma". */
    private val joined = pairs(DevanagariData.nepaliJoined).toList().sortedByDescending { it.first.length }

    private val consonants = Hinglish.consonants + mapOf('छ' to "ch", 'फ' to "f", 'व' to "w")
    private val signs = mapOf(
        '\u093E' to "a", '\u093F' to "i", '\u0940' to "i", '\u0941' to "u", '\u0942' to "u", '\u0943' to "ri", '\u0947' to "e",
        '\u0948' to "ai", '\u094B' to "o", '\u094C' to "au", '\u0949' to "o", '\u0945' to "e", Hinglish.VIRAMA to "",
    )
    private val vowels = mapOf(
        'अ' to "a", 'आ' to "a", 'इ' to "i", 'ई' to "i", 'उ' to "u", 'ऊ' to "u", 'ऋ' to "ri", 'ए' to "e", 'ऐ' to "ai", 'ओ' to "o",
        'औ' to "au", 'ऑ' to "o", 'ऍ' to "e",
    )

    fun spell(word: String): String {
        (usual[word] ?: Hinglish.english[word])?.let { return it }
        split(word)?.let { (before, letters) -> return spell(before) + (if (before in Hinglish.english) " " else "") + letters }
        val letters = word.replace("ज्ञ", "ग्य")
        var result = ""
        var syllables = 0
        for ((i, letter) in letters.withIndex()) {
            val consonant = consonants[letter]
            val vowel = signs[letter] ?: vowels[letter]
            if (consonant != null) {
                val after = letters.drop(i + 1).firstOrNull { it != Hinglish.NUKTA }
                // विचार is "bichar", but वा is "wa"
                val isB = letter == 'व' && i == 0 && after != null && (after == '\u093F' || after == '\u0940' || after !in signs)
                result += if (isB) "b" else consonant
                if (after != null && after in signs) continue
                if (after != null || keepsLastA(letters)) {
                    result += "a"
                    syllables++
                }
            } else if (vowel != null) {
                if (vowel.isNotEmpty()) syllables++
                result += if (letter == 'आ' && i == 0) "aa" else vowel
            } else if (letter == '\u0902') { // ँ, and ं at the end, are not written: कहाँ is "kaha"
                val next = letters.getOrNull(i + 1)
                if (next in consonants) result += if (next!! in "पफबभम") "m" else "n"
            }
        }
        // One syllable that ends in a consonant: काम is "kaam", याद is "yaad"
        if (syllables == 1 && letters.length > 2 && '\u093E' in letters && letters.last() in consonants) result = result.replace("a", "aa")
        return result.replace("chch", "cch")
    }

    private fun split(word: String): Pair<String, String>? =
        joined.firstOrNull { (ending, _) -> word.length > ending.length && word.endsWith(ending) }
            ?.let { (ending, letters) -> word.dropLast(ending.length) to letters }

    /** Whether the "a" that the last consonant has by itself is said: in verbs and after two consonants, but not in घर or काम. */
    private fun keepsLastA(word: String): Boolean {
        val last = word.last()
        if (word.length == 1 || last in "छयह") return true
        if (word[word.length - 2] == Hinglish.VIRAMA) return last !in "टड" || word.endsWith("ष्ट") // पोस्ट and कार्ड are English
        return word.length > 2 && verbEndings.any { word.endsWith(it) }
    }

    private val verbEndings = list("ेर एर ेन एन ैन इन उन ्दिन")

    private fun list(text: String) = text.tokens().map { Normalizer.normalize(it, Normalizer.Form.NFD) }

    /** "के k, संग sanga": what stands for what. */
    fun pairs(text: String): Map<String, String> = text.split(",").map(::list).filter { it.size == 2 }.associate { it[0] to it[1] }
}
