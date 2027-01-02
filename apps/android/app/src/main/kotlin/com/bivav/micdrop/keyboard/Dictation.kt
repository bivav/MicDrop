package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.DictationPipeline
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.EditHistory
import com.bivav.micdrop.core.HistoryStore
import com.bivav.micdrop.core.LanguageCommand
import com.bivav.micdrop.core.LiveLine
import com.bivav.micdrop.core.OutputScript
import com.bivav.micdrop.core.PipelineOutcome
import com.bivav.micdrop.core.SettingsStore
import com.bivav.micdrop.core.Trigger
import com.bivav.micdrop.core.TypingRules
import com.bivav.micdrop.core.VoiceMeter
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/** From a tap on the mic to a message in the text box. */
class Dictation(
    private val box: TextBox,
    private val state: KeyboardState,
    private val typing: Typing,
    private val styles: Styles,
    private val orders: Orders,
    private val recorder: Recorder,
    private val liveLine: (names: List<String>) -> LiveLine,
    private val history: HistoryStore,
    private val settings: SettingsStore,
    private val pipeline: (AppSettings) -> DictationPipeline,
    /** Outlives the keyboard: a dictation under way when it closes still reaches History. */
    private val scope: CoroutineScope,
    private val files: CoroutineDispatcher,
    /** Milliseconds on a clock that never jumps. */
    private val uptime: () -> Long,
    private val now: () -> Long = System::currentTimeMillis,
) {
    /** One dictation, until its message is typed or it is dropped. */
    private inner class Take(
        val isRaw: Boolean,
        /** When the finger started it, on the [uptime] clock. */
        val touchedAt: Long,
    ) {
        private val box = this@Dictation.box.id
        private val restarts = this@Dictation.box.restarts
        val visit = this@Dictation.visit
        var id: String? = null

        /** Raw, typed while it is said. */
        var live: LiveTyping? = null

        /** Completed when it is time to stop listening. True when Android ended it. */
        val end = CompletableDeferred<Boolean>()
        lateinit var job: Job

        /** Still in the box it started in, for sure. */
        val isInItsBox: Boolean get() = this@Dictation.box.id == box && this@Dictation.box.restarts == restarts
    }

    private var take: Take? = null

    /** The one before. It may still be letting go of the microphone. */
    private var last: Job? = null

    /** Changes each time the keyboard closes: a message is only typed in the visit it was spoken in. */
    private var visit = 0
    private var isOpen = false
    private var message: Job? = null

    /** "Mic drop" was all that was said, and when: what is said next is the order. It outlives the keyboard, which may close meanwhile. */
    private var calledAt: Long? = null

    /** What came of a dictation whose keyboard was closed meanwhile, until it is open again. */
    private var untold: Pair<String, Long>? = null

    private var status
        get() = state.status.value
        set(value) { state.status.value = value }

    /** Older versions of Android also say so at a tap in the box, while it is open. */
    fun opened() {
        isOpen = true
        recover()
        sayWhatIsUntold()
    }

    /** What was said until now is written down, and waits in History. */
    fun closed() {
        visit++
        isOpen = false
        take?.end?.complete(false)
    }

    // The mic

    /** [touchedAt] is when the finger did it, on the [uptime] clock: a busy phone handles it later. */
    fun tapMic(touchedAt: Long = uptime()) = press(raw = false, touchedAt)

    /** Holding the mic: exactly what was said, without cleanup. While listening it finishes, like a tap. */
    fun holdMic() = when (status.mic) {
        is Mic.Recording -> finish(uptime() - Design.Time.holdForRaw) // when the finger came down
        else -> press(raw = true, uptime())
    }

    private fun press(raw: Boolean, touchedAt: Long) {
        when (status.mic) {
            Mic.Idle, is Mic.Message -> start(raw || status.style == WritingStyle.RAW, touchedAt)
            is Mic.Recording -> finish(touchedAt)
            is Mic.NeedsSetup, Mic.Processing -> Unit
        }
    }

    /** The second half of a double tap isn't "done". */
    private fun finish(touchedAt: Long) {
        val take = take ?: return
        if (touchedAt - take.touchedAt >= Design.Time.doubleTapMic) take.end.complete(false)
    }

    private fun start(raw: Boolean, touchedAt: Long) {
        if (take != null) return
        rest()
        if (status.mic != Mic.Idle) return
        state.screen.value = Screen.KEYS // they stay while it listens
        message?.cancel()
        onStart()
        val take = Take(raw, touchedAt)
        this.take = take
        status = status.copy(mic = Mic.Idle, isStarting = true)
        val before = last
        take.job = scope.launch {
            // One that hangs must not block dictating for good.
            withTimeoutOrNull(MIC_FREES_WITHIN) { before?.join() }
            run(take)
        }
        last = take.job
    }

    /** Called when a dictation begins: the row, Fix and the menu make way. */
    var onStart: () -> Unit = {}

    /** Called when the mic is free again, to see whether it may be used here. */
    var onRest: () -> Unit = {}

    private fun rest() {
        status = status.copy(mic = Mic.Idle, isStarting = false)
        onRest()
    }

    private suspend fun run(take: Take) {
        var recording: Recording? = null
        var record: DictationRecord? = null
        try {
            val chosen = withContext(files) { settings.load() }
            val isLive = chosen.typesLive(take.isRaw)
            withContext(NonCancellable) {
                record = withContext(files) { begin(take.isRaw, isLive) }
                take.id = record?.id?.also { claimed += it }
            }
            val started = record ?: return fail(take, Strings.Message.storageUnavailable, LONG)
            val live = if (isLive) live(take, started.id, chosen.names) else null
            take.live = live
            try {
                withContext(NonCancellable) {
                    live?.open()
                    recording = recorder.start(history.audioFile(started.id), live?.let { it::add }) { take.end.complete(true) }
                }
            } catch (_: IOException) {
                drop(take)
                return fail(take, Strings.Message.microphoneUnavailable, LONG)
            }
            val mic = recording ?: return
            currentCoroutineContext().ensureActive()
            val start = uptime()
            state.levels.value = List(KeyboardState.LEVELS) { 0f }
            status = status.copy(mic = Mic.Recording(0, take.isRaw), isStarting = false)
            val wasCut = listen(take, mic)
            status = status.copy(mic = Mic.Processing)
            // What was recorded is used even if the end never comes.
            stop(mic)
            recording = null
            write(take, started, seconds = (uptime() - start) / 1000.0, wasCut)
        } catch (cancelled: CancellationException) {
            withContext(NonCancellable) {
                recording?.let { stop(it) }
                drop(take)
            }
            throw cancelled
        } finally {
            take.live?.close()
            take.id?.let { claimed -= it }
        }
    }

    private fun live(take: Take, id: String, names: List<String>) = LiveTyping(
        liveLine(Trigger.HINTS + names), box, id, scope, mayType = { isOpen && take.visit == visit && take.isInItsBox },
        onTyped = {
            typing.resetRun() // it wasn't typed by hand
            typing.updateCanRewrite()
        },
    )

    private fun begin(raw: Boolean, isLive: Boolean): DictationRecord? = try {
        history.begin(recorder.mimeType(isLive), raw, now())
    } catch (_: IOException) {
        null
    }

    /** Counts the seconds and follows the voice, until the end. True when Android ended it. */
    private suspend fun listen(take: Take, recording: Recording): Boolean = coroutineScope {
        val limit = settings.load().maxRecordingSeconds
        val meter = VoiceMeter()
        val watching = launch {
            while (true) {
                val level = meter.strength(recording.level())
                state.levels.value = state.levels.value.drop(1) + level
                delay(LEVEL_EVERY)
            }
        }
        val counting = launch {
            repeat(limit) { second ->
                status = status.copy(mic = Mic.Recording(second, take.isRaw))
                delay(1000)
            }
            take.end.complete(false)
        }
        take.end.await().also {
            watching.cancel()
            counting.cancel()
        }
    }

    private suspend fun stop(recording: Recording) {
        val stopping = scope.launch { recording.stop() }
        withTimeoutOrNull(STOPS_WITHIN) { stopping.join() }
    }

    private suspend fun write(take: Take, record: DictationRecord, seconds: Double, wasCut: Boolean) {
        val isTooShort = seconds * 1000 < Design.Time.shortestRecording ||
            withContext(files) { history.audioFile(record.id).length() } < SMALLEST_AUDIO
        if (isTooShort) {
            drop(take)
            return if (wasCut) fail(take, Strings.Message.microphoneStopped, LONG) else fail(take, Strings.Message.nothingHeard, SHORT)
        }
        // Read once: the style that writes it is the one the row will show.
        val settings = settings.load()
        val heard = take.live?.finish()
        val writer = pipeline(settings)
        // Only the next one can be the order that "mic drop" was said for.
        val called = calledAt
        calledAt = null
        // Raw may have been chosen while it was said.
        val isRaw = record.rawMode || settings.style == WritingStyle.RAW
        var outcome = withContext(files) {
            try {
                history.update(record.copy(seconds = seconds, status = DictationRecord.Status.PENDING, rawMode = isRaw))
            } catch (_: IOException) {
                // The storage is full. The message can still be typed.
            }
            writer.process(record.id, heard, takesOrders = true, isCalled = called != null && record.createdAt - called < CALL_LASTS)
        }
        if (outcome == PipelineOutcome.Nothing) calledAt = called // a cough: the order still comes
        if (outcome is PipelineOutcome.Order) {
            val call = outcome.call
            fun isStill() = isOpen && take.visit == visit && take.isInItsBox
            val live = take.live?.takeIf { it.typed.isNotEmpty() && isStill() }
            if (live != null) {
                // What was typed while it was said ends where the order begins.
                val before = if (call.before.isEmpty()) "" else writer.written(call.before, isRaw = true)
                if (isStill()) live.settle(before)
            }
            val end = orders.carryOut(call, writer, settings, isRaw, isTyped = live != null, ::isStill)
            if (end != Orders.End.NoOrder) return ended(take, call, end, record.id, settings)
            outcome = withContext(files) { writer.process(record.id) }
        }
        val written = withContext(files) { history.all().find { it.id == record.id } } ?: record
        this.take = null
        // Closed meanwhile: it is in History, and never typed anywhere else.
        val wasClosed = !isOpen || take.visit != visit
        fun say(text: String, time: Long) = if (wasClosed) sayOnceOpen(text, time) else show(text, time)
        when (outcome) {
            is PipelineOutcome.Insert -> {
                typing.stopDeleting() // still held, it would delete the message
                val inserted = if (!wasClosed && take.isInItsBox) put(outcome.text, record.id, take.live) else null
                if (inserted == null) return say(Strings.Message.savedToHistory, SHORT)
                typed(inserted, written, settings, wasCut)
                forget(record.id, settings)
            }
            PipelineOutcome.Nothing -> {
                // The app was opened meanwhile, and did it.
                if (written.status == DictationRecord.Status.DONE) return say(Strings.Message.savedToHistory, SHORT)
                say(Strings.Message.nothingHeard, SHORT)
                if (written.status == DictationRecord.Status.EMPTY) forget(record.id, settings)
            }
            is PipelineOutcome.Failed -> say(outcome.error.message, LONG)
            is PipelineOutcome.Order -> Unit // only once
        }
    }

    /**
     * History keeps what an order wrote, and the words of one that couldn't be carried out: they may have been no order at all.
     * Words that were said before an order stay too, when it took them back.
     */
    private suspend fun ended(take: Take, call: Trigger.Call, end: Orders.End, id: String, settings: AppSettings) {
        this.take = null
        if (end == Orders.End.Called) calledAt = now()
        val message = when (end) {
            is Orders.End.Written -> Strings.Message.orderPart.takeIf { end.isPart }
            is Orders.End.Answered -> Strings.Message.orderAnswered
            is Orders.End.Refused -> end.why
            is Orders.End.Failed -> end.why
            Orders.End.Called -> Strings.Message.orderEmpty
            Orders.End.Left -> Strings.Message.savedToHistory
            is Orders.End.Done, Orders.End.NoOrder -> null
        }
        when {
            message == null -> rest()
            !isOpen || take.visit != visit -> sayOnceOpen(message, LONG)
            else -> show(message, LONG)
        }
        typing.updateCapitals()
        val written = when (end) {
            is Orders.End.Written -> end.text
            is Orders.End.Answered -> end.text
            is Orders.End.Done -> end.typed
            is Orders.End.Refused -> end.typed.ifEmpty { return }
            Orders.End.Called -> ""
            is Orders.End.Failed, Orders.End.Left, Orders.End.NoOrder -> return
        }
        withContext(files) {
            when {
                !settings.keepsHistory || written.isEmpty() && call.before.isEmpty() -> delete(id)
                written.isNotEmpty() -> keep(written, id)
            }
        }
    }

    /** What an order wrote, below the order itself. */
    private fun keep(text: String, id: String) {
        val record = history.all().find { it.id == id } ?: return
        try {
            history.update(record.copy(cleaned = text, status = DictationRecord.Status.DONE))
            history.deleteAudio(id)
        } catch (_: IOException) {
            // The storage is full. The order is in History without it.
        }
    }

    /** What of the message is in the box now, with the space before it. Null when something else was typed between its words. */
    private fun put(text: String, id: String, live: LiveTyping?): String? {
        if (live != null && live.typed.isNotEmpty()) return live.settle(text)
        return TypingRules.textToInsert(text, box.before).also { box.insert(it, EditHistory.Kind.Whole(id)) }
    }

    /** With History off, nothing of a dictation stays once it is typed. What failed, or couldn't be typed, does: it would be lost. */
    private suspend fun forget(id: String, settings: AppSettings) {
        if (!settings.keepsHistory) withContext(files) { delete(id) }
    }

    private fun typed(inserted: String, record: DictationRecord, settings: AppSettings, wasCut: Boolean) {
        typing.resetRun() // it wasn't typed by hand
        typing.updateCanRewrite()
        rest()
        typing.updateCapitals()
        val said = LanguageCommand.parse(record.raw.orEmpty())
        val isRaw = record.rawMode || record.status == DictationRecord.Status.RAW_ONLY
        val script = settings.script(said.script)
        val isTyped = record.rawMode && record.status == DictationRecord.Status.DONE && script !is OutputScript.Always
        val raw = record.cleaned?.takeIf { isTyped } ?: said.asSaid
        val heard = said.takeIf { it.needsSpelling && !isTyped && script !is OutputScript.Always }
        styles.offer(inserted, raw, script, if (isRaw) WritingStyle.RAW else settings.style, heard)
        if (wasCut) show(Strings.Message.microphoneStoppedEarly, LONGER)
        else if (settings.writesIn != null && record.status == DictationRecord.Status.RAW_ONLY) show(Strings.Message.cannotTranslate, LONG)
    }

    /** Nothing is typed. */
    private fun fail(take: Take, text: String, time: Long) {
        if (this.take === take) this.take = null
        if (isOpen) show(text, time) else rest()
    }

    /** Deletes the record and its recording. */
    private suspend fun drop(take: Take) {
        val id = take.id ?: return
        withContext(files) { delete(id) }
    }

    private fun delete(id: String) {
        try {
            history.delete(id)
        } catch (_: IOException) {
            // It stays in History.
        }
    }

    /** ✕. Drops the dictation under way: nothing is typed, and its record is deleted. */
    fun cancel() {
        val take = take ?: return
        this.take = null
        take.job.cancel()
        take.live?.takeBack()
        rest()
    }

    // Messages

    /** Shows [text] for a moment. */
    fun show(text: String, time: Long) {
        message?.cancel()
        val shown = Mic.Message(text)
        status = status.copy(mic = shown, isStarting = false)
        message = scope.launch {
            delay(time)
            if (status.mic == shown) rest()
        }
    }

    private fun sayOnceOpen(text: String, time: Long) {
        untold = text to time
        rest()
        sayWhatIsUntold()
    }

    /** Not over a dictation or another message: then the next time. */
    private fun sayWhatIsUntold() {
        val (text, time) = untold ?: return
        if (!isOpen || status.mic != Mic.Idle || status.isStarting) return
        untold = null
        show(text, time)
    }

    // Recovery

    /** Finishes what was left when the keyboard was killed or there was no connection. It goes to History only. */
    private fun recover() {
        if (status.mic is Mic.NeedsSetup) return
        scope.launch {
            val ids = withContext(files) { history.recoverable(now()) }.map { it.id } - claimed
            claimed += ids
            try {
                for (id in ids) withContext(files) { pipeline(settings.load()).process(id) }
            } finally {
                claimed -= ids.toSet()
            }
        }
    }

    companion object {
        const val SHORT = 2000L
        const val LONG = 3000L
        const val LONGER = 4000L
        private const val LEVEL_EVERY = 100L
        private const val MIC_FREES_WITHIN = 3000L
        private const val STOPS_WITHIN = 5000L

        /** For so long what is said after "mic drop" alone is the order. */
        private const val CALL_LASTS = 15_000L

        /** In bytes. Less can't hold a word. */
        private const val SMALLEST_AUDIO = 1024

        /** Dictations being recorded or written in this process, so that recovering never does one twice. */
        private val claimed = mutableSetOf<String>()
    }
}
