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

    /** Puts a space before the text when it goes after a word. */
    public fun textToInsert(dictated: String, before: String?): String {
        val last = before?.lastOrNull()
        if (dictated.isEmpty() || last == null || last.isSpace() || last in noSpaceAfter) return dictated
        return " $dictated"
    }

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
