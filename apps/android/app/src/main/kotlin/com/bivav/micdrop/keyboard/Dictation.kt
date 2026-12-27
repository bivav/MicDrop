package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.DictationError
import com.bivav.micdrop.core.DictationPipeline
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.HistoryStore
import com.bivav.micdrop.core.LanguageCommand
import com.bivav.micdrop.core.PipelineOutcome
import com.bivav.micdrop.core.SettingsStore
import com.bivav.micdrop.core.TypingRules
import com.bivav.micdrop.core.VoiceMeter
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

/** From a tap on the mic to a message in the text box, and changing its style afterwards. */
class Dictation(
    private val box: TextBox,
    private val state: KeyboardState,
    private val typing: Typing,
    private val words: WordSuggester,
    private val recorder: Recorder,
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
    private var restyling: Job? = null
    private var restyleOffer: Job? = null
    private var message: Job? = null

    /** The dictation just typed, in its latest style, until its words are learned. */
    private var dictated: String? = null

    private var status
        get() = state.status.value
        set(value) { state.status.value = value }

    /** Older versions of Android also say so at a tap in the box, while it is open. */
    fun opened() {
        isOpen = true
        recover()
    }

    /** What was said until now is written down, and waits in History. */
    fun closed() {
        visit++
        isOpen = false
        leaveVoice()
        endRestyle()
        take?.end?.complete(false)
    }

    // The mic

    /** [touchedAt] is when the finger did it, on the [uptime] clock: a busy phone handles it later. */
    fun tapMic(touchedAt: Long = uptime()) = press(raw = false, touchedAt)

    /** Holding the mic: exactly what was said, without cleanup. While listening it finishes, like a tap. */
    fun holdMic() = press(raw = true, uptime())

    private fun press(raw: Boolean, touchedAt: Long) {
        when (status.mic) {
            Mic.Idle, is Mic.Message -> start(raw, touchedAt)
            is Mic.Recording -> finish(touchedAt)
            is Mic.NeedsSetup, Mic.Processing -> Unit
        }
    }

    /** ✓ is where the mic was: the second half of a double tap isn't "done". */
    private fun finish(touchedAt: Long) {
        val take = take ?: return
        if (touchedAt - take.touchedAt >= Design.Time.doubleTapMic) take.end.complete(false)
    }

    private fun start(raw: Boolean, touchedAt: Long) {
        if (take != null) return
        rest()
        if (status.mic != Mic.Idle) return
        state.screen.value = Screen.VOICE
        message?.cancel()
        endRestyle()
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

    /** Called when a dictation begins: Fix and Undo make way. */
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
            withContext(NonCancellable) {
                record = withContext(files) { begin(take.isRaw) }
                take.id = record?.id?.also { claimed += it }
            }
            val started = record ?: return fail(take, Strings.Message.storageUnavailable, LONG)
            try {
                withContext(NonCancellable) {
                    recording = recorder.start(history.audioFile(started.id)) { take.end.complete(true) }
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
            take.id?.let { claimed -= it }
        }
    }

    private fun begin(raw: Boolean): DictationRecord? = try {
        history.begin(recorder.mimeType, raw, now())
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
        // Read once: the level that cleans it up is the one the style chips will show.
        val settings = settings.load()
        val outcome = withContext(files) {
            try {
                history.update(record.copy(seconds = seconds, status = DictationRecord.Status.PENDING))
            } catch (_: IOException) {
                // The storage is full. The message can still be typed.
            }
            pipeline(settings).process(record.id)
        }
        this.take = null
        if (!isOpen || take.visit != visit) {
            // Closed meanwhile: it is in History, and never typed anywhere else.
            return rest()
        }
        when (outcome) {
            is PipelineOutcome.Insert -> if (take.isInItsBox) type(outcome.text, record.id, settings, wasCut)
            else show(Strings.Message.savedToHistory, SHORT)
            PipelineOutcome.Nothing -> show(Strings.Message.nothingHeard, SHORT)
            is PipelineOutcome.Failed -> show(outcome.error.message, LONG)
        }
    }

    private suspend fun type(text: String, id: String, settings: AppSettings, wasCut: Boolean) {
        val inserted = TypingRules.textToInsert(text, box.before)
        box.insert(inserted)
        typing.resetRun() // it wasn't typed by hand
        dictated = text.takeIf { box.kind.learns }
        rest()
        typing.updateCapitals()
        if (wasCut) show(Strings.Message.microphoneStoppedEarly, LONGER)
        val target = box.id
        val record = withContext(files) { history.all().find { it.id == id } }
        if (box.id == target && take == null && box.before.endsWith(inserted)) offerRestyle(inserted, record, settings)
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

    /** Drops the dictation under way: nothing is typed, and its record is deleted. */
    fun cancel() {
        val take = take ?: return
        this.take = null
        take.job.cancel()
        rest()
    }

    /** ✕ on the voice screen, or ⌨ when nothing is under way. */
    fun closeVoice() {
        cancel()
        leaveVoice()
    }

    private fun leaveVoice() {
        if (state.screen.value == Screen.VOICE) state.screen.value = Screen.KEYS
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

    // Styles

    private fun offerRestyle(inserted: String, record: DictationRecord?, settings: AppSettings) {
        val transcript = record?.raw?.ifEmpty { null } ?: return
        val selected = when {
            record.rawMode || record.status == DictationRecord.Status.RAW_ONLY -> Style.RAW
            settings.hasCustomPrompt -> null
            else -> Style.of(settings.cleanupLevel)
        }
        val results = buildMap {
            put(Style.RAW, LanguageCommand.parse(transcript).text)
            val cleaned = record.cleaned
            if (selected != null && !cleaned.isNullOrEmpty()) put(selected, cleaned)
        }
        status = status.copy(restyle = Restyle(transcript, inserted, selected, results = results, box = box.id))
        endOfferLater()
    }

    private fun endOfferLater() {
        restyleOffer?.cancel()
        restyleOffer = scope.launch {
            delay(Design.Time.restyleOffer)
            endRestyle()
        }
    }

    /** The dictation is settled: its words are learned, and its style no longer changes. */
    fun endRestyle() {
        dictated?.let { text -> scope.launch { words.learn(text, isComplete = true, isDictated = true) } }
        dictated = null
        restyling?.cancel()
        restyleOffer?.cancel()
        if (status.restyle != null) status = status.copy(restyle = null)
    }

    /** Something else changed the text or the cursor. */
    fun textChanged() {
        val offer = status.restyle
        if (offer == null) {
            if (dictated != null && !box.before.endsWith(dictated.orEmpty())) endRestyle()
        } else if (offer.box != box.id || !TypingRules.canReplace(box.before, offer.inserted, if (box.hasSelection) "x" else null)) {
            endRestyle()
        }
    }

    /** Puts the same dictation there in another style. */
    fun restyle(style: Style) {
        val offer = status.restyle ?: return
        if (offer.pending != null || offer.selected == style || status.mic != Mic.Idle) return
        offer.results[style]?.let { return apply(it, style) }
        status = status.copy(restyle = offer.copy(pending = style))
        val startedIn = visit
        restyling = scope.launch {
            val text = try {
                pipeline(settings.load()).restyle(offer.transcript, style.level)
            } catch (error: DictationError) {
                status = status.copy(restyle = status.restyle?.copy(pending = null))
                show(error.message, LONG) // the styles come back afterwards
                return@launch
            }
            if (visit == startedIn) apply(text, style)
        }
    }

    private fun apply(text: String, style: Style) {
        val offer = status.restyle ?: return
        val new = TypingRules.replacementText(text, offer.inserted, box.before)
        if (offer.box != box.id || !box.replaceBefore(offer.inserted, new)) {
            endRestyle()
            return show(Strings.Message.changedCannotReplace, SHORT)
        }
        typing.resetRun()
        if (dictated != null) dictated = text
        status = status.copy(
            restyle = offer.copy(inserted = new, selected = style, pending = null, results = offer.results + (style to text)),
        )
        endOfferLater()
        typing.updateCapitals()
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

        /** In bytes. Less can't hold a word. */
        private const val SMALLEST_AUDIO = 1024

        /** Dictations being recorded or written in this process, so that recovering never does one twice. */
        private val claimed = mutableSetOf<String>()
    }
}
