package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.EditHistory
import com.bivav.micdrop.core.EnglishLetters
import com.bivav.micdrop.core.LiveLine
import com.bivav.micdrop.core.RawText
import com.bivav.micdrop.core.Trigger
import com.bivav.micdrop.core.TypingRules
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/**
 * Raw, while it is said: what is heard goes in at the cursor, only in the box the dictation started in. Nothing is taken
 * back meanwhile. When all of it was said, [settle] puts right what the line left out, or wrote differently.
 */
class LiveTyping(
    private val line: LiveLine,
    private val box: TextBox,
    /** Of this dictation, to undo it as one step. */
    name: String,
    private val scope: CoroutineScope,
    /** Something may be typed now, and still in the right box. */
    private val mayType: () -> Boolean,
    private val onTyped: () -> Unit,
) {
    private val kind = EditHistory.Kind.Whole(name)

    /** Exactly what it put in the box. */
    var typed = ""
        private set

    /** The same, without the space before it. */
    private var shown = ""
    private var isOver = false

    fun open() = line.open { all -> scope.launch { hear(all) } }

    /** On the microphone's thread. */
    fun add(sound: ByteArray) = line.add(sound)

    /** Everything that was heard, or null when the recording has to be used. */
    suspend fun finish(): String? {
        val last = line.finish()
        isOver = true
        return last.text.takeIf { last.isWhole }
    }

    private fun hear(all: String) {
        if (isOver || !mayType() || box.hasSelection) return
        // Nothing of "mic drop, …" is typed, so the first words wait until they can't be that. After other words too: those are typed up to there.
        if (typed.isEmpty() && Trigger.beginning(all, isWhole = false) != Trigger.Beginning.WORDS) return
        val next = next(ready(Trigger.words(all).ready)) ?: return
        val more = if (typed.isEmpty()) TypingRules.textToInsert(next, box.before) else next
        typed += more
        shown += next
        box.insert(more, kind)
        onTyped()
    }

    /** As Raw is written, in English letters. A Hindi or Nepali word is only ready when it is whole: how it is written depends on all of its letters. */
    private fun ready(all: String): String {
        val last = all.indexOfLast { it.isWhitespace() }
        val isWhole = !EnglishLetters.missing(all.substring(maxOf(last, 0)))
        // A space goes in with the next word.
        return RawText.write(EnglishLetters.spellOut(if (isWhole) all else all.substring(0, maxOf(last, 0))).trim(), isGrowing = true)
    }

    /** What comes after [shown], or null when there is nothing more. */
    private fun next(all: String): String? {
        if (all.startsWith(shown)) return all.substring(shown.length).ifEmpty { null }
        // Whether it is Hindi or Nepali became clear later, and the words before are written differently: go on with the next one.
        val words = all.split(SPACES)
        val known = shown.split(SPACES).size
        return if (words.size > known) " " + words.drop(known).joinToString(" ") else null
    }

    /** Makes what was typed into [text]. What is there then, or null, with nothing changed, when something else was typed meanwhile. */
    fun settle(text: String): String? {
        val whole = if (text.isEmpty()) "" else typed.takeWhile { it.isWhitespace() } + text
        return if (whole == typed && box.before.endsWith(typed) || put(whole)) whole else null
    }

    /** Nothing of it stays, unless something else was typed after it. */
    fun takeBack() {
        close()
        if (typed.isNotEmpty() && mayType()) put("")
    }

    fun close() {
        isOver = true
        line.close()
    }

    private fun put(new: String) = box.replaceMessage(typed, typed.length, new, kind).also { if (it) typed = new }

    private companion object {
        val SPACES = Regex("\\s+")
    }
}
