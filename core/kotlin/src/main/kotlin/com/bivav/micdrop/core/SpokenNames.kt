package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Prompts

/**
 * Names and words that dictations get wrong, spelled as the user wants them, the newest first. They go to OpenAI with every
 * dictation: to the speech model, which then listens for them, and to the one that writes. The wording is in
 * `shared/data/prompts`.
 */
public object SpokenNames {
    /** OpenAI doesn't say how many it takes, or how long. */
    public const val MOST: Int = 100
    public const val LONGEST: Int = 60

    /**
     * [names] with what was [typed] or pasted. A comma or a new line starts another name. One that is there already takes the
     * new spelling. A full list stays as it is.
     */
    public fun adding(typed: String, names: List<String>): List<String> {
        val all = names.toMutableList()
        val new = mutableListOf<String>()
        for (name in clean(split(typed))) {
            val place = all.indexOfFirst { isSame(it, name) }
            if (place >= 0) all[place] = name else new += name
        }
        return new.take(maxOf(0, MOST - all.size)) + all
    }

    /** [names] with what was [typed] in the place of [old]. Nothing typed changes nothing. One that is there already is there once. */
    public fun changing(old: String, typed: String, names: List<String>): List<String> {
        val new = clean(split(typed))
        val place = names.indexOf(old)
        if (place < 0 || new.isEmpty()) return names
        fun others(some: List<String>) = some.filter { name -> new.none { isSame(it, name) } }
        val before = others(names.take(place))
        val after = others(names.drop(place + 1))
        return before + new.take(maxOf(1, MOST - before.size - after.size)) + after
    }

    /** What the keyboard can suggest of [names]. Of a longer one ("Pashupatinath Temple") that is each word English doesn't have. */
    public fun typed(names: List<String>, list: SwipeWords): List<String> = names.flatMap { name ->
        val parts = name.tokens()
        val words = parts.mapNotNull { Words.word(it)?.let(Words::plain) }
        if (parts.size < 2) words else words.filter { it.characterCount > 1 && list.commonness(it.lowercase()) == null }
    }.distinctBy { it.lowercase() }

    /** What was [typed] and isn't in [names], because there was no room. It stays in the field. */
    public fun left(typed: String, names: List<String>): String =
        split(typed).mapNotNull { clean(listOf(it)).firstOrNull() }.filter { name -> names.none { isSame(it, name) } }.joinToString(", ")

    private fun split(typed: String) = typed.split { it == ',' || it.isNewline() }

    private inline fun String.split(isEnd: (Char) -> Boolean): List<String> {
        val parts = mutableListOf(StringBuilder())
        for (letter in this) if (isEnd(letter)) parts += StringBuilder() else parts.last().append(letter)
        return parts.map { it.toString() }
    }

    /** Once each, and only what may be sent: OpenAI refuses the whole request over a <, a > or a line break in a name. */
    public fun clean(names: List<String>): List<String> {
        val all = mutableListOf<String>()
        for (one in names) {
            val name = one.filter { it != '<' && it != '>' }.tokens().joinToString(" ").characters().take(LONGEST).joinToString("")
            if (name.isNotEmpty() && all.none { isSame(it, name) }) all += name
            if (all.size == MOST) break
        }
        return all
    }

    public fun isSame(one: String, other: String): Boolean = one.equals(other, ignoreCase = true)

    /** A [prompt] for writing a dictation, with the [names]. */
    public fun told(prompt: String, names: List<String>): String {
        val known = clean(names).ifEmpty { return prompt }
        return prompt + (if (prompt.endsWith("\n")) "\n" else "\n\n") + Prompts.names.replace("{names}", known.joinToString(", ")) + "\n"
    }
}
