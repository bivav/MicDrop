package com.bivav.micdrop.core

/** The message Fix works on: the whole text, however it got there (typed, dictated, pasted). */
public object MessageToFix {
    /** About how much of a long text is taken: this much up to its end, starting at most [MAX_AHEAD] past the cursor. */
    public const val MAX_LENGTH: Int = 2000
    public const val MAX_AHEAD: Int = 1000

    /** Stands in for a picture or other attachment. Never deleted: it couldn't be put back. */
    private const val ATTACHMENT = '\uFFFC'

    public data class Message(
        val text: String,
        /** How much of [text] is before the cursor, in UTF-16 units. */
        val beforeCursor: Int,
    )

    public fun isWorthFixing(text: String): Boolean = text.characters().any { it.isLetter() }

    /**
     * The part of the text to fix, from what stands [before] and [after] the cursor: up to an attachment on either
     * side, and only about [MAX_LENGTH] of a long text, from the start of a word.
     */
    public fun around(before: String, after: String): Message {
        val end = wholeCharacters(after.takeWhile { it != ATTACHMENT }, MAX_AHEAD)
        val start = visiblePart(before)
        val room = (MAX_LENGTH - end.length).coerceAtLeast(0)
        if (start.length <= room) return Message(start + end, start.length)
        val tail = start.takeLastCharacters(room)
        val space = tail.indexOfFirst { it.isSpace() }
        val kept = if (space >= 0) tail.substring(space + 1) else tail
        return Message(kept + end, kept.length)
    }

    private fun wholeCharacters(text: String, limit: Int): String =
        if (text.length <= limit) text else text.takeCharacters(limit)

    /** The text before the cursor, after any attachment. */
    public fun visiblePart(before: String): String = before.takeLastWhile { it != ATTACHMENT }

    public data class Edit(
        /** What stays at the start: mentions and formatting there survive. */
        val kept: String,
        val deleted: String,
        val inserted: String,
    )

    /** Changes [old] into [new] while touching as little as possible: everything before the first difference stays. */
    public fun edit(old: String, new: String): Edit {
        val kept = old.characters().zip(new.characters()).takeWhile { (a, b) -> a == b }.joinToString("") { it.first }
        return Edit(kept, old.substring(kept.length), new.substring(kept.length))
    }
}
