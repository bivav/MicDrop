package com.bivav.micdrop.core

/** Hindi and Nepali are typed in English letters, unless "in Nepali" or "in Hindi" was said. */
public object EnglishLetters {
    /**
     * For letters that are neither English nor Devanagari, such as Bengali ones: to readable Latin ones. Plain Kotlin can't,
     * so each app gives what its system has.
     */
    @Volatile
    public var otherScripts: (String) -> String = { it }

    /** True when there is a letter of another script in it, such as हिंदी. Emojis, symbols and é are fine. */
    public fun missing(text: String): Boolean =
        text.codePoints().anyMatch { Character.isAlphabetic(it) && it > 0x24F && it !in 0x1E00..0x1EFF }

    /** Without the internet: Hindi and Nepali as people text them, other scripts letter by letter, which is only readable. */
    public fun spellOut(text: String): String {
        if (!missing(text)) return text
        val written = Hinglish.write(text)
        return if (missing(written)) otherScripts(written) else written
    }

    /**
     * Hinglish or Romanized Nepali with a sentence or a word in Hindi letters in it, as the AI writes it now and then: all of
     * it in English letters. Text in Hindi letters has English words in it, but never "hai" or "ko" in English letters, so it
     * stays.
     */
    public fun evened(text: String): String {
        if (!missing(text)) return text
        if (text.lowercase().words().toSet().count { it in small } < 2) return text
        // Hindi has no capital letters, so a sentence that was in it begins with a small one.
        val isPolite = text.characters().firstOrNull { it.isLetter() }?.isUpper() == true
        var startsSentence = isPolite
        return spellOut(text).characters().joinToString("") { character ->
            val written = if (startsSentence && character.isLetter()) character.uppercase() else character
            if (character.isLetter() || character.isNumber()) startsSentence = false
            else if (isPolite && character in ENDS) startsSentence = true
            written
        }
    }

    private const val ENDS = ".!?।\n"
    private val small = setOf(
        "hai", "hain", "ka", "ki", "ke", "ko", "aur", "aap", "aapka", "aapke", "aapki", "tum", "tumhara", "mein", "nahi", "kya", "bahut", "din",
        "bhi", "raho",
        "cha", "chha", "ra", "lai", "timi", "timro", "tapai", "tapaiko", "malai", "mero", "hos", "huncha", "pani", "ma",
    )
}
