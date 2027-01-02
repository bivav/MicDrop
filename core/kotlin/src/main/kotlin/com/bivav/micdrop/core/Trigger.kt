package com.bivav.micdrop.core

/** "Mic drop, turn this into bullet points": what comes after "mic drop" is an order, not text to type. The same in every app. */
public object Trigger {
    public const val NAME: String = "Mic drop"

    /**
     * The speech model listens for them, as for the names of the user. Without the first it writes "make drop" or "Mark drop"
     * now and then. With that one alone, "Mike dropped the kids" becomes "Mic drop the kids".
     */
    public val HINTS: List<String> = listOf(NAME, "Mike dropped")

    /** "Let's meet at five. Mic drop, make that formal": the words before it are for the box, and the rest is an order. */
    public data class Call(
        /** Empty when "mic drop" came first. */
        val before: String = "",
        /** The order, with "mic drop" in front, so that a sentence that only names it can be told from one. */
        val sentence: String,
    ) {
        public companion object {
            /** "Mic drop" was said on its own, and this is what came next: all of it is the order. */
            public fun after(heard: String): Call = Call(sentence = "$NAME, $heard")
        }
    }

    /** Null when nobody calls it. A sentence that isn't an order after all is still typed: the AI says so ("dictation"). */
    public fun call(heard: String): Call? {
        val first = start.find(heard)
        val from = first?.let { it.range.last + 1 } ?: 0
        val inside = calls(heard, from)
        // "Mic drop is great. Mic drop, make this formal": the second one is meant.
        if (first != null && (!isNamed(heard.substring(from).characters()) || inside.none { it.isPlain })) return Call(sentence = heard)
        val found = inside.firstOrNull { it.isPlain } ?: inside.firstOrNull() ?: return null
        // "He won the debate, mic drop.": nothing is asked for, so it is typed with the rest.
        if (heard.substring(found.end).words().isEmpty()) return null
        return Call(heard.substring(0, found.start).trimmed(), heard.substring(found.start))
    }

    /** The order after "mic drop" at the start, or null when it doesn't begin so. */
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

    /** What of the words that are typed while they are said goes in the box for certain. [isCalled]: an order comes after them. */
    public data class Words(val ready: String, val isCalled: Boolean)

    /**
     * It ends where "mic drop" is called, and before a last word that may be the beginning of it. For words that don't begin
     * with it.
     */
    public fun words(heard: String): Words {
        calls(heard, 0).firstOrNull()?.let { return Words(heard.substring(0, it.start), isCalled = true) }
        val last = unfinished.matchEntire(heard) ?: unfinishedMisheard.matchEntire(heard)
        return Words(last?.groupValues?.get(1) ?: heard, isCalled = false)
    }

    // In the middle

    private class Place(
        val start: Int,
        val end: Int,
        /** A pause before or after it says so. */
        val isPlain: Boolean,
    )

    /** Every place after [from] where it may be called. */
    private fun calls(heard: String, from: Int): List<Place> {
        // What it is misheard as are common words, so those only count after a pause. When they are no order, the AI says so.
        val misheard = misheard.findAll(heard, from).filter { match ->
            heard.substring(0, match.range.first).trimEnd().lastOrNull()?.let { it in ".!?;:…।" } == true
        }
        return (named.findAll(heard, from) + misheard).sortedBy { it.range.first }.mapNotNull { place(heard, it.range.first, it.range.last + 1) }.toList()
    }

    /** Null when it is only talked about there. */
    private fun place(heard: String, start: Int, end: Int): Place? {
        val before = heard.substring(0, start).characters()
        val rest = heard.substring(end).characters()
        val last = before.lastOrNull()
        if (last != null && (last.isLetter() || last.isNumber() || last in "'’-_@/.")) return null
        val next = rest.firstOrNull()
        // "Mic Drop's", "micdrop.app"
        if (next != null && (next in "'’-‐‑_/@" || next == "." && rest.getOrNull(1)?.isLetter() == true)) return null
        val said = before.dropLastWhile { it.isSpace() }
        val pause = said.lastOrNull()?.let { it in ".,!?;:…।—–-)\"”" } ?: true
        val word = said.takeLastWhile(::isOfWord).joinToString("").lowercase()
        if (!pause && (word in naming || isFirst(word, before)) || isNamed(rest)) return null
        val isPlain = pause || rest.firstOrNull { !it.isSpace() }?.let { it in ",.:;!?…" } ?: true
        // "I saw Mike drop the glass"
        if (!isPlain && heard.startsWith("mike", start, ignoreCase = true)) return null
        return Place(start, end, isPlain)
    }

    private fun isOfWord(character: String) = character.isLetter() || character == "'" || character == "’"

    /** "Download Mic Drop now": the only word of its sentence so far does something with it. "Okay mic drop" calls it. */
    private fun isFirst(word: String, before: List<String>): Boolean {
        val sentence = before.takeLastWhile { it !in ".!,?;:…।\n" }.joinToString("").split(SPACES).filter { it.isNotEmpty() }
        return sentence.size == 1 && word !in callings && !word.all { it in "uhm" }
    }

    /** "… is a nice keyboard": it is only talked about. */
    private fun isNamed(rest: List<String>): Boolean {
        val word = rest.dropWhile { it.isSpace() }.takeWhile(::isOfWord).joinToString("").lowercase()
        // "Mic Drop crashes", "writes", "needs": what it does, and no order.
        val isDoing = word.length > 3 && word.endsWith("s") && !word.endsWith("ss") && !word.endsWith("us") && word.replace('’', '\'') !in endingInS
        return word in talkedAbout || isDoing
    }

    private val SPACES = Regex("""[\s\p{Z}]+""")
    private val endingInS = setOf("this", "that's", "what's", "let's", "thanks", "always", "it's")

    /** What is plainly "mic drop". */
    private val named = Regex(
        """(?:mic|mc|mick|mik|mike|माइक|माईक|मिक)(?:[\s\p{Z}]*|[-‐‑])(?:drop|ड्रॉप|ड्राप|ड्रोप|ड्रप)(?![\p{L}\p{M}\p{N}])""", RegexOption.IGNORE_CASE,
    )
    private val misheard = Regex("""(?:my|make|mark|mac|mack|might|nick)[\s\p{Z}]+drop(?![\p{L}\p{M}\p{N}])""", RegexOption.IGNORE_CASE)
    private val unfinished = Regex(
        """((?:[\s\S]*[\s\p{Z}.,!?;:…।"(—–])?)(?:m|mi|mic|mc|mick|mik|mike|माइक|माईक|मिक)(?:[\s\p{Z}-]+(?:d|dr|dro)?)?""", RegexOption.IGNORE_CASE,
    )
    private val unfinishedMisheard = Regex(
        """([\s\S]*[.!?;:…।\n][\s\p{Z}]+)(?:my|make|mark|mac|mack|might|nick)(?:[\s\p{Z}]+(?:d|dr|dro)?)?""", RegexOption.IGNORE_CASE,
    )

    /** Right before it, without a pause, they say that it is a thing: "he did a mic drop", "in Mic Drop". */
    private val naming = setOf(
        "a", "an", "the", "this", "that", "his", "her", "my", "your", "our", "their", "its", "another", "one", "every", "each", "no", "any",
        "of", "in", "on", "with", "without", "to", "for", "from", "by", "about", "at", "into", "called", "named", "use", "used", "using", "uses",
        "like", "love", "try", "is", "was", "are", "be", "or", "real", "total", "big", "says", "say", "said", "saying", "install", "open",
        "download", "update", "restart", "start", "close", "quit", "launch", "test", "need", "needs", "want", "wants", "new", "via",
        "after", "before", "if", "when", "whenever", "while", "until", "than", "as", "because", "think", "thinks", "whether", "does", "did",
        "can", "will", "how", "why",
        "ek", "ye", "yeh", "yo", "एक", "ये", "यह", "यो",
    )
    private val talkedAbout = setOf(
        "is", "isn't", "isn’t", "was", "wasn't", "wasn’t", "has", "had", "does", "doesn't", "doesn’t", "did", "didn't", "didn’t", "are", "were",
        "will", "won't", "won’t", "should", "shouldn't", "shouldn’t", "would", "must", "might", "may", "moment", "moments", "app", "keyboard",
        "and", "or", "hai", "tha", "cha",
    )

    // At the start

    private fun isCalling(word: String) = word in callings || word.all { it in "um" } || word.all { it in "uh" }

    private val callings = setOf("hey", "hi", "ok", "okay", "अरे", "हे", "ओके")
    private val firsts = setOf("mic", "mc", "mick", "mik", "mike", "माइक", "माईक", "मिक", "my", "make", "mark", "mac", "mack", "might", "nick", "mid", "big")

    /**
     * Also what the speech model hears for it now and then ("Make drop.", "My drop,"), but then only when a pause follows.
     * Only a space or a hyphen stands between the two words, or "Mike, drop the kids at school" would be one. A drop-off is
     * none.
     */
    private val start = Regex(
        """^[\s\p{Z}\p{P}]*(?:(?:hey|hi|ok|okay|um+|uh+|अरे|हे|ओके)[\s\p{Z}\p{P}]+)?""" +
            """(?:(?:mic|mc|mick|mik|mike|माइक|माईक|मिक)(?:[\s\p{Z}]*|[-‐‑])(?:drop|ड्रॉप|ड्राप|ड्रोप|ड्रप)(?![\p{L}\p{M}\p{N}]|[-‐‑]\p{L})|मिड्रॉ[पड](?![\p{L}\p{M}])""" +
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
