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
}
