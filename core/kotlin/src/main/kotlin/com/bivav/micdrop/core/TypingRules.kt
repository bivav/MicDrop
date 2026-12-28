package com.bivav.micdrop.core

public enum class ShiftState { OFF, ONCE, LOCKED }

public object TypingRules {
    /** Characters after which dictated text should not get a leading space. */
    private val noSpaceAfter = setOf('(', '"', '\u201C', '\'', '[', '{', '/', '-')

    /** Smallest piece of a text box that still counts as "our text" when the app shows only part of it. */
    public const val minTruncatedMatch: Int = 20

    /**
     * Whether [inserted] (the last dictation) can be replaced in place: it still stands right before the cursor and
     * nothing is selected. An app may show only the end of its text; [minTruncatedMatch] characters of it are enough.
     */
    public fun canReplace(before: String?, inserted: String, selected: String?): Boolean {
        if (inserted.isEmpty() || before.isNullOrEmpty() || !selected.isNullOrEmpty()) return false
        return before.endsWith(inserted) || inserted.endsWith(before) && before.characterCount >= minTruncatedMatch
    }

    /**
     * What replaces [inserted] when it is written in another style. Spacing is worked out again from what stands
     * before it. When that isn't shown, the spacing [inserted] had is kept.
     */
    public fun replacementText(text: String, inserted: String, before: String?): String {
        val shown = before.orEmpty()
        if (shown.endsWith(inserted)) return textToInsert(text, shown.dropLast(inserted.length))
        return inserted.takeWhile { it.isSpace() } + text
    }

    /**
     * The whole [message] with the last dictation in it ([inserted]) changed to [text]. The cursor was right after it, with
     * [before] and [after] shown around it. The message stays as it was if the dictation isn't in it, or if it could be in two
     * places.
     */
    public fun message(message: String, inserted: String, text: String, before: String, after: String): String {
        if (inserted.isEmpty()) return message
        var ends = message.characters().runningFold(0) { end, character -> end + character.length }.filter { end ->
            val said = message.substring(0, end)
            said.endsWith(inserted) && (said.endsWith(before) || before.endsWith(said)) && message.startsWith(after, end)
        }
        // Nothing is shown past a line break
        if (ends.size > 1 && after.isEmpty()) ends = ends.filter { message.getOrNull(it)?.isNewline() ?: true }
        val end = ends.singleOrNull() ?: return message
        val lead = message.substring(0, end - inserted.length)
        return lead + textToInsert(text, lead) + message.substring(end)
    }

    /** Puts a space before the text when it goes after a word. */
    public fun textToInsert(dictated: String, before: String?): String {
        val last = before?.lastOrNull()
        if (dictated.isEmpty() || last == null || last.isSpace() || last in noSpaceAfter) return dictated
        if (hasNoSpaces(last) || hasNoSpaces(dictated.first())) return dictated
        return " $dictated"
    }

    /** Japanese and Chinese letters and their full stops: no spaces are written around them. */
    private fun hasNoSpaces(letter: Char): Boolean = letter in '\u3000'..'\u30FF' || letter in '\u3400'..'\u9FFF' || letter in '\uFF00'..'\uFFEF'

    /** At the start of the text, of a line, or after the end of a sentence and a space. */
    public fun shouldAutoCapitalize(before: String?): Boolean {
        if (before.isNullOrEmpty()) return true
        if (before.lastOrNull { it != ' ' }?.isNewline() == true) return true
        return before.endsWith(". ") || before.endsWith("! ") || before.endsWith("? ")
    }

    /** Whether a second space should turn the first into a full stop: only after a letter or a digit. */
    public fun doubleSpaceReplacement(before: String?): Boolean {
        if (before == null || !before.endsWith(" ")) return false
        val previous = before.dropLast(1).characters().lastOrNull() ?: return false
        return previous.isLetter() || previous.isNumber()
    }

    public fun nextShift(state: ShiftState, doubleTap: Boolean): ShiftState = when {
        doubleTap -> ShiftState.LOCKED
        state == ShiftState.OFF -> ShiftState.ONCE
        else -> ShiftState.OFF
    }

    /** Held down, shift always gives capitals, also when pressing it just turned off a sentence's capital. */
    public fun shiftBeforeCharacter(state: ShiftState, shiftHeld: Boolean): ShiftState =
        if (shiftHeld && state == ShiftState.OFF) ShiftState.ONCE else state

    public fun shiftAfterCharacter(state: ShiftState, shiftHeld: Boolean): ShiftState =
        if (!shiftHeld && state == ShiftState.ONCE) ShiftState.OFF else state

    /**
     * After letters were typed while shift was held, it turns off. Otherwise it was a tap and stays as it is.
     * [letterPressed]: a finger is still on a letter pressed during the hold, which gets its capital when it lifts.
     */
    public fun shiftAfterHoldRelease(state: ShiftState, typedDuringHold: Boolean, letterPressed: Boolean): ShiftState = when {
        state == ShiftState.LOCKED -> state
        letterPressed -> ShiftState.ONCE
        typedDuringHold -> ShiftState.OFF
        else -> state
    }
}
