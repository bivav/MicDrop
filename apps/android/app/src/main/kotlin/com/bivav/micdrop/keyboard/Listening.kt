package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.DictationPipeline
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.EditHistory
import com.bivav.micdrop.core.Heard
import com.bivav.micdrop.core.HistoryStore
import com.bivav.micdrop.core.PipelineOutcome
import com.bivav.micdrop.core.SettingsStore
import com.bivav.micdrop.core.TypingRules
import com.bivav.micdrop.core.VoiceMeter
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import java.io.File
import java.io.IOException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Without a tap: it listens by itself in every box, writes at each pause, and does what Return does at a whistle. The rules are in
 * `shared/features/listening.md`, and the same as on the iPhone.
 */
class Listening(
    private val box: TextBox,
    private val state: KeyboardState,
    private val typing: Typing,
    private val styles: Styles,
    private val orders: Orders,
    private val dictation: Dictation,
    private val recorder: Recorder,
    makeEar: () -> (sound: ByteArray) -> List<Heard>,
    private val around: Around,
    private val history: HistoryStore,
    private val settings: SettingsStore,
    private val pipeline: (AppSettings) -> DictationPipeline,
    private val scope: CoroutineScope,
    private val files: CoroutineDispatcher,
    /** Milliseconds on a clock that never jumps. */
    private val uptime: () -> Long,
    now: () -> Long,
    private val feedback: Feedback,
    private val pressReturn: () -> Unit,
) {
    /** Why it doesn't listen by itself, though it could. Until the next box, or a tap on the mic. */
    private enum class Rest { TYPED, QUIET, ENDED }

    /** What was said, on its way into the box. */
    private class Sentence(val said: ByItself.Said, val answer: Deferred<Answer>)
    private class Answer(val outcome: PipelineOutcome, val record: DictationRecord)

    private val byItself = ByItself(recorder, history, scope, files, uptime, now, makeEar)
    private var listensByItself = false
    private var whistlePressesReturn = false

    /** The user dropped the mic: it stays off in every box, for a whistle too, until a tap calls it back. */
    private var isDropped = false
        set(new) {
            if (new == field) return
            field = new
            try {
                settings.isMicDropped = new
            } catch (_: IOException) {
                // The storage is full. It counts until Android ends the keyboard.
            }
        }
    private var rest: Rest? = null

    /** The user tapped the mic: then it listens also while something plays. */
    private var isAsked = false
    private var watch: Job? = null

    /** The box it listens in, and whether that was empty when it was last looked at. */
    private var ownBox = box.ident
    private var wasEmpty = true

    // On the [uptime] clock: when it began to listen by itself, when somebody was last heard, the last key, and the phone's last sound.
    private var ownStart = 0L
    private var quietSince = 0L
    private var touchedAt = 0L
    private var deletedAt = LONG_AGO
    private var soundAt = LONG_AGO

    /** The sentences that are being written, and the last of them: each waits for the one before. */
    private val written = mutableListOf<Sentence>()
    private var last: Job? = null

    /** So many didn't get into their box. */
    private var lost = 0

    /** Changes with ✕: what comes back later is dropped. */
    private var token = 0
    private var meter = VoiceMeter()

    private var status
        get() = state.status.value
        set(value) { state.status.value = value }

    init {
        byItself.begins = { box.ident to (status.style == WritingStyle.RAW) }
        byItself.onChange = ::changed
        byItself.onLevel = { if (status.own != Own.OFF) state.levels.value = state.levels.value.drop(1) + meter.strength(it) }
        byItself.onSaid = ::write
        byItself.onWhistle = ::whistled
        byItself.onEnd = { never, cut ->
            rest = Rest.ENDED
            if (never || cut) say(if (never) Strings.Message.microphoneUnavailable else Strings.Message.microphoneStoppedEarly, Dictation.LONG)
        }
        byItself.mic.waits = dictation::freed
        dictation.takesTap = ::tap
        dictation.lent = byItself.mic::released
        dictation.wroteBefore = { last?.join() }
        dictation.onCancel = ::cancel
        typing.onTyped = ::touched
    }

    /** From when the keyboard is there until it goes. Older versions of Android also say so at a tap in the box, while it is open. */
    fun opened(chosen: AppSettings) {
        listensByItself = chosen.listensByItself
        whistlePressesReturn = chosen.whistlePressesReturn
        isDropped = settings.isMicDropped
        byItself.longest = chosen.maxRecordingSeconds
        if (!listensByItself && !whistlePressesReturn) return closed()
        if (watch != null) return look()
        ownBox = box.ident
        wasEmpty = box.isEmpty
        beginAnew()
        watch = scope.launch {
            while (true) {
                look()
                delay(LOOKS)
            }
        }
    }

    fun closed() {
        watch?.cancel()
        watch = null
        byItself.wish(Wish())
    }

    private fun beginAnew() {
        rest = null
        isAsked = false
        touchedAt = uptime()
    }

    /**
     * How the microphone should be now. Looked at twice a second, and at once when something happened. Only what is now counts, not how it
     * came to that: so nothing that was missed, or came in another order, can leave it on or keep it off.
     */
    fun look() {
        if (watch == null) return
        byItself.mic.check()
        if (byItself.isOpen && around.isMakingSound) soundAt = uptime()
        if (box.ident != ownBox) {
            byItself.handOn() // said for the box before
            if (box.id != ownBox.id) {
                beginAnew()
                wasEmpty = box.isEmpty
            }
            ownBox = box.ident
        }
        // The app emptied it, so it was sent: the next message can be said again
        if (box.isEmpty && !wasEmpty && (rest == Rest.TYPED || rest == Rest.QUIET) && uptime() - deletedAt > DELETED) beginAnew()
        wasEmpty = box.isEmpty
        val wish = if (canListen) wish() else Wish()
        if (wish.isOn && !byItself.wish.isOn && !isAsked && (around.isPlaying || around.isRecorded)) return
        if (wish.words && !byItself.wish.words) ownStart = uptime()
        byItself.wish(wish)
    }

    private fun wish(): Wish {
        val now = uptime()
        if (status.own == Own.QUIET && status.sentences == 0 && now - quietSince > PATIENCE) rest = Rest.QUIET
        val words = listensByItself && !isDropped && rest == null
        if (words) touchedAt = now
        return Wish(words, whistle = whistlePressesReturn && !isDropped && rest != Rest.ENDED && now - touchedAt < WHISTLE_PATIENCE)
    }

    /** The box is one to write in, and nothing else is going on: no dictation, no menu, no row, no message that is being changed, no call. */
    private val canListen: Boolean
        get() = with(status) {
            dictation.isOpen && box.isOpen && box.kind.isOpenToListen && !isDictating && (mic == Mic.Idle || mic is Mic.Message) &&
                row == null && !isFixing && menu == null && state.draft.value == null &&
                (state.screen.value == Screen.KEYS || state.screen.value == Screen.EMOJI) && around.isScreenOn && !around.isCalling
        }

    private fun changed() {
        val new = byItself.state
        if (new != status.own) {
            if (status.own == Own.OFF) {
                meter = VoiceMeter()
                state.levels.value = List(KeyboardState.LEVELS) { 0f }
            }
            quietSince = uptime()
        }
        status = status.copy(own = new, isTappedOff = status.isTappedOff && new == Own.OFF, hearsWhistles = byItself.isOpen && new == Own.OFF)
    }

    /**
     * The mic drops it and calls it back, when it is turned on. False where it can't listen by itself: there the mic is as always, and it
     * stays dropped. Held, too.
     */
    private fun tap(touchedAt: Long): Boolean {
        if (!listensByItself || watch == null || status.isDictating || !box.isOpen || !box.kind.isOpenToListen) return false
        if (byItself.wish.words) {
            if (touchedAt - ownStart > TAP_TOO_SOON) {
                isDropped = true
                status = status.copy(isTappedOff = true)
            }
        } else {
            state.screen.value = Screen.KEYS
            typing.onEdit() // the row, Fix and the menu make way
            if (!canListen) return false
            dictation.hush()
            isDropped = false
            beginAnew()
            isAsked = true
        }
        look()
        return true
    }

    /** Who types doesn't talk. */
    private fun touched(isWriting: Boolean, isDeleting: Boolean) {
        touchedAt = uptime()
        if (isDeleting) deletedAt = touchedAt
        if (isWriting && rest == null) rest = Rest.TYPED
        look()
    }

    /** A dictation begins that somebody asked for: the microphone is for that one now. */
    fun lend() = byItself.wish(Wish())

    // What was said

    /** Written while it goes on listening, and typed in the order they were said. */
    private fun write(said: ByItself.Said) {
        if (said.seconds * 1000 < Design.Time.shortestRecording) return byItself.discard(said)
        val chosen = settings.load()
        val token = token
        val visit = dictation.visit
        val before = last
        status = status.copy(sentences = status.sentences + 1)
        val sentence = Sentence(said, scope.async { send(said, chosen) })
        written += sentence
        last = scope.launch {
            before?.join()
            val answer = sentence.answer.await()
            if (token != this@Listening.token) return@launch
            val isThere = put(answer.outcome, answer.record, chosen) { token == this@Listening.token && visit == dictation.visit && isIn(said.box) }
            if (token != this@Listening.token) return@launch
            if (!isThere) lost++
            written -= sentence
            status = status.copy(sentences = status.sentences - 1)
            quietSince = uptime()
        }
    }

    private fun isIn(wanted: TextBox.Ident) = dictation.isOpen && box.isOpen && box.ident == wanted

    private suspend fun send(said: ByItself.Said, chosen: AppSettings): Answer {
        val record = said.record.await() ?: return Answer(PipelineOutcome.Nothing, FULL)
        Dictation.claimed += record.id
        try {
            return withContext(files) {
                val sent = shrunk(record).copy(
                    seconds = said.seconds, status = DictationRecord.Status.PENDING,
                    rawMode = record.rawMode || chosen.style == WritingStyle.RAW, // chosen while it was said
                )
                try {
                    history.update(sent)
                } catch (_: IOException) {
                    // The storage is full. The message can still be typed.
                }
                val outcome = pipeline(chosen).process(record.id, takesOrders = true)
                Answer(outcome, stored(record))
            }
        } finally {
            Dictation.claimed -= record.id
        }
    }

    private fun stored(record: DictationRecord) = history.all().find { it.id == record.id } ?: record

    private fun shrunk(record: DictationRecord): DictationRecord {
        var small: File? = null
        try {
            small = File.createTempFile("said", null)
            val type = recorder.shrink(history.audioFile(record.id), small) ?: return record
            if (history.replaceAudio(record.id, small, type)) return record.copy(mimeType = type)
        } catch (_: IOException) {
            // It is sent as it is.
        } finally {
            small?.delete()
        }
        return record
    }

    /** False when the words didn't get into their box. [isStill]: they may be typed, and into that box. */
    private suspend fun put(outcome: PipelineOutcome, record: DictationRecord, chosen: AppSettings, isStill: () -> Boolean): Boolean {
        if (record === FULL) return fail(Strings.Message.storageUnavailable)
        when (outcome) {
            is PipelineOutcome.Insert -> {
                if (!isStill()) {
                    say(Strings.Message.savedToHistory, Dictation.SHORT)
                    return false
                }
                typing.stopDeleting() // still held, it would delete the message
                styles.end()
                val inserted = TypingRules.textToInsert(outcome.text, box.before)
                box.insert(inserted, EditHistory.Kind.Whole(record.id))
                typing.resetRun() // it wasn't typed by hand
                typing.updateCanRewrite()
                // Not while it listens: the row takes the place of all else
                if (status.own == Own.OFF && status.sentences == 1 && !status.isDictating) dictation.offerRow(inserted, record, chosen) else styles.settle(inserted)
                typing.updateCapitals()
                if (dictation.isUntranslated(record, chosen)) say(Strings.Message.cannotTranslate, Dictation.LONG)
                dictation.forget(record.id, chosen)
                return true
            }
            is PipelineOutcome.Order -> return carryOut(outcome.said, record, chosen, isStill)
            PipelineOutcome.Nothing -> { // a cough: nothing to talk about
                dictation.forget(record.id, chosen)
                return true
            }
            is PipelineOutcome.Failed -> return fail(outcome.error.message)
        }
    }

    /** The next one would fail as well. */
    private fun fail(why: String): Boolean {
        rest = Rest.ENDED
        say(why, Dictation.LONG)
        return false
    }

    /** "Mic drop, …". False when nothing came of it: then a whistle after it sends nothing. */
    private suspend fun carryOut(words: String, record: DictationRecord, chosen: AppSettings, isStill: () -> Boolean): Boolean {
        val token = token
        val end = orders.carryOut(words, chosen, isStill)
        if (token != this.token) return false
        if (end == Orders.End.NoOrder) {
            val answer = withContext(files) { Answer(pipeline(chosen).process(record.id), stored(record)) }
            return token == this.token && put(answer.outcome, answer.record, chosen, isStill)
        }
        dictation.told(end)?.let { say(it, Dictation.LONG) }
        dictation.settle(end, record.id, chosen)
        return end is Orders.End.Written || end == Orders.End.Done
    }

    /** Not over a dictation: somebody asked for that one. */
    private fun say(text: String, time: Long) {
        if (!dictation.isOpen) dictation.sayOnceOpen(text, time) else if (!status.isDictating) dictation.show(text, time)
    }

    // The whistle

    /**
     * Return, after the words that were said before it. When one of them didn't get there, or the user is elsewhere by then, nothing is
     * pressed: what is sent can't be taken back. Nor when the phone itself made a sound: a few ringtones sound like a whistle.
     */
    private fun whistled() {
        if (!canListen || around.isMakingSound || uptime() - soundAt < SOUND_RINGS) return
        touchedAt = uptime()
        byItself.handOn()
        val waits = status.sentences > 0
        val before = last
        val lostBefore = lost
        val token = token
        val visit = dictation.visit
        val here = box.ident
        last = scope.launch {
            before?.join()
            if (waits) delay(WORDS_SETTLE) // the app still puts them in
            fun isStill() = token == this@Listening.token && visit == dictation.visit
            if (!isStill() || lost != lostBefore || !isIn(here) || !canListen) return@launch
            feedback.key()
            val text = box.before
            pressReturn()
            delay(LINE_SHOWS)
            // A whistle is there to send. Where Return only starts a line, that goes again. Not when something else was typed meanwhile
            if (isStill() && dictation.isOpen && box.id == here.id && typing.takeBackLine(text)) say(Strings.Message.cannotSend, Dictation.LONG)
        }
    }

    /** ✕: neither what is being said is written, nor what is on its way. While it listens, the mic is dropped as well. */
    private fun cancel() {
        if (status.own == Own.OFF && status.sentences == 0) return
        token++
        if (byItself.wish.words) isDropped = true
        byItself.drop()
        for (sentence in written) {
            sentence.answer.cancel()
            byItself.discard(sentence.said)
        }
        written.clear()
        last = null
        status = status.copy(sentences = 0)
        look()
    }

    private companion object {
        const val LOOKS = 500L

        /** How long nobody may talk before the microphone goes off, and for a whistle how long no key may be touched. */
        const val PATIENCE = 30_000L
        const val WHISTLE_PATIENCE = 60_000L

        /** A tap this soon after it began by itself was meant to begin it. */
        const val TAP_TOO_SOON = 1000L

        /** Emptied this soon after the delete key, it wasn't sent. */
        const val DELETED = 1000L

        /** How long the phone's own sounds are still in the room, or on their way through the ear. */
        const val SOUND_RINGS = 2000L
        const val WORDS_SETTLE = 250L

        /** How long an app has to send the message, or to show the new line. */
        const val LINE_SHOWS = 600L
        const val LONG_AGO = Long.MIN_VALUE / 2

        /** In place of what couldn't be stored. */
        val FULL = DictationRecord("", createdAt = 0, mimeType = "")
    }
}
