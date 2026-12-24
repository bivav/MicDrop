package com.bivav.micdrop.core

/**
 * What the user typed by hand since the last dictation, fix or change of text box: a mirror of what the keyboard's own
 * keys put before the cursor. Words are learned from it.
 */
public class TypedRun(text: String = "") {
    public var text: String = text
        private set

    /** The run began right after a letter: its first letters are only a piece of a word. */
    private var startsInsideWord = false

    /** The keyboard inserted [added]. [before] is what the text box had before it. */
    public fun insert(added: String, before: String? = null) {
        if (text.isEmpty()) {
            val last = before?.characters()?.lastOrNull()
            startsInsideWord = last != null && (last.isLetter() || last.isNumber() || last == "'" || last == "’")
        }
        text += added
        if (text.length > MAX_LENGTH && text.characterCount > MAX_LENGTH) {
            var tail = text.takeLastCharacters(MAX_LENGTH)
            val space = tail.indexOfFirst { it.isSpace() }
            if (space >= 0) {
                tail = tail.substring(space)
                startsInsideWord = false
            }
            text = tail
        }
    }

    /** The keyboard deleted [length] UTF-16 units. Deleting past the start of the run just empties it. */
    public fun deleteBackward(length: Int) {
        text = text.dropLast(length)
    }

    public fun reset() {
        text = ""
        startsInsideWord = false
    }

    /** The run without a piece of a word at its start: what words are learned from. */
    public val wholeWords: String
        get() = if (startsInsideWord) text.dropWhile { !it.isSpace() } else text

    /** Without the white space around it: what gets sent to proofreading. */
    public val core: String get() = text.trimmed()

    /** [fixed] (the proofread [core]) with the run's own white space around it. */
    public fun replacement(fixed: String): String =
        text.takeWhile { it.isSpace() } + fixed.trimmed() + text.takeLastWhile { it.isSpace() }

    public companion object {
        public const val MAX_LENGTH: Int = 1000
    }
}
