package com.bivav.micdrop.core

/** "Mic drop, turn this into bullet points": words that start with "mic drop" are an order, not text to type. The same in every app. */
public object Trigger {
    /** The order after "mic drop", or null when it is ordinary dictation. */
    public fun command(heard: String): String? = start.find(heard)?.let { heard.substring(it.range.last + 1) }

    public enum class Beginning { ORDER, WORDS, MAYBE }

    /** The same while the words still come in: `MAYBE` until it can't be "mic drop" any more. [isWhole]: nothing comes after it. */
    public fun beginning(heard: String, isWhole: Boolean): Beginning {
        if (command(heard) != null) return Beginning.ORDER
        if (isWhole) return Beginning.WORDS
        val mayGrow = heard.characters().lastOrNull()?.let { it.isLetter() || it.isNumber() } ?: true // the last word
        var said = heard.lowercase().words()
        fun hasWhole() = said.size > 1 || said.size == 1 && !mayGrow
        while (hasWhole() && isCalling(said.first())) said = said.drop(1)
        if (!hasWhole()) return Beginning.MAYBE
        val isOpen = said.first() in firsts && (said.size == 1 || said.size == 2 && mayGrow)
        return if (isOpen) Beginning.MAYBE else Beginning.WORDS
    }

    private fun isCalling(word: String) = word in callings || word.all { it in "um" } || word.all { it in "uh" }

    private val callings = setOf("hey", "hi", "ok", "okay", "अरे", "हे", "ओके")
    private val firsts = setOf("mic", "mick", "mik", "mike", "माइक", "माईक", "मिक", "my", "make", "mark", "mac", "mack", "might", "nick", "mid", "big")

    /**
     * Also what the speech model hears for it now and then ("Make drop.", "My drop,"), but then only when a pause follows. A
     * sentence that isn't an order after all is still typed: the AI says so ("dictation"). Only a space or a hyphen stands
     * between the two words, or "Mike, drop the kids at school" would be one. A drop-off is none.
     */
    private val start = Regex(
        """^[\s\p{Z}\p{P}]*(?:(?:hey|hi|ok|okay|um+|uh+|अरे|हे|ओके)[\s\p{Z}\p{P}]+)?""" +
            """(?:(?:mic|mick|mik|mike|माइक|माईक|मिक)(?:[\s\p{Z}]*|[-‐‑])(?:drop|ड्रॉप|ड्राप|ड्रोप)(?![\p{L}\p{M}\p{N}]|[-‐‑]\p{L})|मिड्रॉ[पड](?![\p{L}\p{M}])""" +
            """|(?:my|make|mark|mac|mack|might|nick|mid|big)[\s\p{Z}]+drop(?=[\s\p{Z}]*[,.:;!?…]))[\s\p{Z}\p{P}]*""",
        RegexOption.IGNORE_CASE,
    )
}

/** The words, without what is between them. A vowel sign belongs to its letter. */
internal fun String.words(): List<String> {
    val all = mutableListOf(StringBuilder())
    for (character in characters()) if (character.isLetter() || character.isNumber()) all.last().append(character) else all += StringBuilder()
    return all.filter { it.isNotEmpty() }.map { it.toString() }
}
