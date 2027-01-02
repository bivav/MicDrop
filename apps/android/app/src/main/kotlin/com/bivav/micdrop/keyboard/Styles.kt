package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.CleanupPrompt
import com.bivav.micdrop.core.DictationError
import com.bivav.micdrop.core.EditHistory
import com.bivav.micdrop.core.LanguageCommand
import com.bivav.micdrop.core.MessageToFix
import com.bivav.micdrop.core.OpenAIClient
import com.bivav.micdrop.core.OutputScript
import com.bivav.micdrop.core.RawText
import com.bivav.micdrop.core.Rewrite
import com.bivav.micdrop.core.SpokenNames
import com.bivav.micdrop.core.TypedRun
import com.bivav.micdrop.core.TypingRules
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * The row after a dictation, or for text that was typed: ✕ · Raw · Balanced · Polish. It writes the message in another way,
 * and Polish goes one step further with every tap.
 */
class Styles(
    private val box: TextBox,
    private val state: KeyboardState,
    private val typing: Typing,
    private val words: WordSuggester,
    private val client: OpenAIClient,
    private val scope: CoroutineScope,
    /** Milliseconds on a clock that never jumps. */
    private val uptime: () -> Long,
    private val show: (text: String, time: Long) -> Unit,
    /** What is chosen is also how the next dictation is written. */
    private val setStyle: (WritingStyle) -> Unit,
    /** Names to spell right. */
    private val names: () -> List<String>,
) {
    /** What the row was before and after something was written for it, so that Undo and Redo take it along. */
    private class Step(val before: StyleRow, var after: StyleRow? = null)

    private val steps = HashMap<String, Step>()
    private var writing: Job? = null
    private var expiry: Job? = null
    private var touchedAt = Long.MIN_VALUE / 2

    /** The dictation the row is about, as it is written now, until its words are learned. */
    private var dictated: String? = null

    private var status
        get() = state.status.value
        set(value) { state.status.value = value }
    private var row
        get() = status.row
        set(value) { status = status.copy(row = value) }

    /** A dictation just went in as [inserted]. [raw]: the words as they were said. [script]: what it is written in, and the row's others. */
    fun offer(inserted: String, raw: String, script: OutputScript?, way: WritingStyle, heard: LanguageCommand.Parsed? = null) {
        end()
        dictated = inserted.trim().takeIf { box.kind.learns }
        if (raw.isEmpty() || !box.before.endsWith(inserted)) return end()
        row = StyleRow(raw, inserted.trim(), script, heard, first = way, inserted, way, place = box.place)
        endLater()
    }

    /** A dictation just went in, and there is no row for it. */
    fun settle(inserted: String) {
        end()
        dictated = inserted.trim().takeIf { box.kind.learns }
        end()
    }

    /** The star: the row for what is in the box. Nothing is changed or asked for that. */
    fun open() {
        if (row != null || status.isFixing || !status.canRewrite || status.mic != Mic.Idle || status.isStarting) return
        touchedAt = uptime()
        row = StyleRow(raw = "", written = "", isTyped = true, place = box.place)
    }

    /** ✕: the row goes, the text stays as it is. What is being written is dropped. */
    fun close() {
        if (row == null) return
        end()
        typing.updateSuggestions()
    }

    /** Hides the row. The dictation is settled now: its words are learned. */
    fun end() {
        dictated?.let { text -> scope.launch { words.learn(text, isComplete = true, isDictated = true) } }
        dictated = null
        writing?.cancel()
        expiry?.cancel()
        steps.clear()
        if (row != null) row = null
    }

    /** Unless something was written for it, or the user opened it: then it stays. */
    private fun endLater() {
        expiry?.cancel()
        val row = row ?: return
        if (row.versions.isNotEmpty() || row.isTyped) return
        expiry = scope.launch {
            delay(Design.Time.restyleOffer)
            end()
        }
    }

    /** Something else changed the text or the cursor. While something is written, that is looked at before it goes in. */
    fun textChanged() {
        val row = row ?: return
        if (row.place.box != box.id || !row.isWorking && row.place != box.place) end()
    }

    /** The second tap of a double tap, on the star or on an option, would already write something. */
    fun tap(way: WritingStyle) {
        val chosen = row?.way
        if (uptime() - touchedAt < Design.Time.doubleTapMic && (chosen == way || chosen == null)) return
        touchedAt = uptime()
        choose(way)
    }

    /**
     * Raw is the words as they were said or typed, in the language everything is always written in. Balanced and Polish write
     * their first version, or show the last one they wrote. Chosen once more, Polish writes the next one, and the others stay as they are.
     */
    fun choose(way: WritingStyle) {
        val row = row ?: return
        if (row.isWorking || status.mic != Mic.Idle) return
        if (row.way == way) {
            if (way == WritingStyle.POLISH && status.canRewrite) rewrite(row, way)
            return
        }
        // Always in one language, or heard in other letters: Raw has to be written as well, unless the dictation was.
        val writesRaw = way == WritingStyle.RAW && row.first != WritingStyle.RAW && (row.script is OutputScript.Always || row.heard != null)
        val message = row.message
        if (message != null) {
            val known = row.versions[way]?.last() ?: when (way) {
                row.first -> message.start
                WritingStyle.RAW -> message.raw.takeIf { !writesRaw }
                else -> null
            }
            if (known == null) return rewrite(row, way)
            if (!put(row, row.copy(way = way, message = message.with(known)), message.text, message.beforeCursor, known)) return
            typing.setRun(if (message.isHandTyped) known else "")
        } else {
            if (writesRaw || way != WritingStyle.RAW && way != row.first) return rewrite(row, way)
            if (row.isTyped) { // nothing was written yet: it is as it was typed
                this.row = row.copy(way = way)
                return setStyle(way)
            }
            // The rest of the message doesn't matter for this.
            val text = row.dictation(way)
            val new = TypingRules.replacementText(text, row.inserted, box.before)
            if (!put(row, row.copy(way = way, inserted = new), row.inserted, row.inserted.length, new)) return
            typing.resetRun()
            if (dictated != null) dictated = text
        }
        setStyle(way)
        endLater()
    }

    private fun StyleRow.dictation(way: WritingStyle?) = if (way == WritingStyle.RAW && first != way) raw else written
    private fun Rewritten.with(text: String) = copy(text = text, beforeCursor = text.length) // the cursor is at its end then

    /** Puts [new] in place of [old], and shows [after]. Only when that is really what is there. */
    private fun put(before: StyleRow, after: StyleRow, old: String, beforeCursor: Int, new: String): Boolean {
        val name = UUID.randomUUID().toString()
        if (box.id != before.place.box || !box.replaceMessage(old, beforeCursor, new, EditHistory.Kind.Whole(name))) {
            end()
            show(Strings.Message.changedCannotReplace, Dictation.SHORT)
            return false
        }
        steps[name] = Step(before)
        row = after.copy(place = box.place, isWorking = false)
        typing.updateCapitals()
        return true
    }

    /**
     * Balanced or Polish: the first version from the message as it was, the next one of Polish from the one before. Or Raw, when
     * what was said has to be translated: only the dictation, not what else is in the message.
     */
    private fun rewrite(was: StyleRow, way: WritingStyle) {
        if (box.hasSelection) return show(Strings.Message.deselectFirst, Dictation.SHORT)
        expiry?.cancel()
        val message = was.message ?: read(was)
        // What the dictation was written as is the first version of that option.
        val versions = if (was.message == null && was.first != null && was.first != WritingStyle.RAW) was.versions + (was.first to listOf(message.start)) else was.versions
        val known = was.copy(message = message, versions = versions)
        // Balanced keeps everything that was said, and Polish may have left some of it out.
        val last = versions[way]?.last() ?: if (way == WritingStyle.POLISH) message.start else message.raw
        // What was taken back while it was said isn't written: "at 10:30, no wait, 11:15".
        val isRaw = way == WritingStyle.RAW
        val isSpoken = isRaw || way !in versions && (was.first == WritingStyle.RAW || was.first == WritingStyle.POLISH && way == WritingStyle.BALANCED)
        if (!MessageToFix.isWorthFixing(last)) return stay(known, Strings.Message.nothingToPolish)
        row = known.copy(way = way, isWorking = true)
        writing = scope.launch {
            val rewrite = if (way == WritingStyle.BALANCED) Rewrite.BALANCED else Rewrite.POLISH
            val original = TypedRun(if (isRaw) was.raw else last)
            var isFinal = true
            val answer = try {
                if (isRaw && was.heard != null) client.spelled(was.heard, names())
                    ?: was.heard.asSaid.also { isFinal = false } // by rules for now, and asked for again the next time
                else if (isRaw) RawText.write(client.cleanup(original.core, SpokenNames.told(CleanupPrompt.raw(was.script ?: OutputScript.Romanized), names())))
                else client.rewrite(original.core, rewrite, isSpoken, was.script, names())
            } catch (error: DictationError) {
                return@launch stay(known, error.withoutHistory, Dictation.LONG)
            }
            val isGood = when (rewrite.verdict(original.core, answer, isSpoken, was.script)) {
                Rewrite.Verdict.GOOD -> true
                Rewrite.Verdict.NO_FURTHER -> if (way in versions) return@launch stay(known, Strings.Message.looksGood) else false
                Rewrite.Verdict.REFUSED -> return@launch stay(known, Strings.Message.cannotRewrite)
            }
            // Already as good as it gets: that is the first version.
            var new = if (isGood) original.replacement(answer) else last
            if (isRaw && isGood) {
                val words = new
                new = message.written(words)
                // Nowhere, or in two places.
                if (new == message.written(was.inserted) && words != was.inserted.trim()) return@launch stay(known, Strings.Message.cannotRewrite)
            }
            val after = known.copy(way = way, message = message.with(new), versions = if (isFinal) versions + (way to versions[way].orEmpty() + new) else versions)
            if (!put(known, after, message.text, message.beforeCursor, new)) return@launch
            typing.setRun(if (message.isHandTyped) new else "")
            setStyle(way)
            if (!isGood && !isRaw) show(Strings.Message.looksGood, Dictation.SHORT)
        }
    }

    /** The whole message, with the dictation in it as it was said, and as it was written first. */
    private fun read(row: StyleRow): Rewritten {
        val before = box.before
        val after = box.after
        val message = box.message()
        fun with(text: String) = TypingRules.message(message.text, row.inserted, text, before, after)
        return Rewritten(message.text, message.beforeCursor, with(row.raw), with(row.written), ::with, isHandTyped = typing.run.text == message.text)
    }

    /** The text is as it was, and so is what was chosen. [text] says why. */
    private fun stay(row: StyleRow, text: String, time: Long = Dictation.SHORT) {
        this.row = row
        endLater()
        show(text, time)
    }

    /** Undo or Redo changed the text: the row as it was at that step, or none when the step is older than the row. */
    fun walked(kind: EditHistory.Kind, isBack: Boolean) {
        val now = row ?: return
        val step = (kind as? EditHistory.Kind.Whole)?.let { steps[it.name] }
        val then = if (isBack) step?.before else step?.after
        if (then == null) {
            if (!now.isTyped) dictated = null // it was the dictation: nothing to learn from
            return end()
        }
        if (isBack) step?.after = now
        row = then.copy(place = box.place, message = then.message?.let { it.with(it.text) })
        if (then.message == null && dictated != null) dictated = then.dictation(then.way)
        then.way?.let(setStyle)
        endLater()
    }
}

/** Without "saved to History": nothing was. */
val DictationError.withoutHistory: String
    get() = when (this) {
        DictationError.Offline -> Strings.Message.offline
        DictationError.Timeout -> Strings.Message.slow
        is DictationError.Server -> Strings.Message.error
        DictationError.NoCredit -> Strings.Message.noCredit
        DictationError.SpendLimit -> Strings.Message.spendLimit
        DictationError.Busy -> Strings.Message.busy
        else -> message
    }
