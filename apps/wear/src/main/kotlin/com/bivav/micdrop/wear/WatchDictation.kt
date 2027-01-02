package com.bivav.micdrop.wear

import com.bivav.micdrop.core.WritingLanguage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

/** Records on the watch while it listens. */
interface Recorder {
    /** How loud it is now, 0 to 1. */
    val level: Float

    /** False when the microphone can't be had. */
    fun start(): Boolean

    /** What it heard, or null when there was nothing. */
    fun stop(): Recording?
    fun cancel()
}

/** One dictation's sound, kept on the watch until its text is in. */
class Recording(val sound: ByteArray, val seconds: Double)

/** How the phone should write it. [language]: null for the spoken one. */
data class Request(val isRaw: Boolean, val language: WritingLanguage?)

/** MicDrop on the phone, which writes. */
fun interface Writer {
    suspend fun write(recording: Recording, request: Request): Written
}

sealed interface Written {
    data class Text(val text: String) : Written
    data object PhoneAway : Written
    data class Failed(val message: String) : Written
}

/** The box the keyboard types into. A new [id] is another box, or the same one afresh. */
interface Box {
    val id: Int
    fun before(): String
    fun type(words: String)
    fun delete(count: Int)
}

enum class Why { PHONE_AWAY, FAILED }

sealed interface State {
    data object Idle : State
    data class Listening(val isRaw: Boolean) : State
    data class Writing(val isRaw: Boolean) : State

    /** The recording is kept until it can be written: a tap tries again, ✕ drops it. */
    data class Kept(val isRaw: Boolean, val why: Why, val message: String? = null) : State
}

/**
 * A dictation on the watch: a tap listens, a tap finishes, the phone writes and the text is typed into the box it started in.
 * Without the phone the recording is kept. See `shared/features/wear.md`.
 */
class WatchDictation(private val scope: CoroutineScope, private val recorder: Recorder, private val writer: Writer, private val box: Box) {
    private val now = MutableStateFlow<State>(State.Idle)
    val state: StateFlow<State> = now

    /** For the next dictation. */
    val isRaw = MutableStateFlow(false)
    val language = MutableStateFlow<WritingLanguage?>(null)

    private var kept: Recording? = null
    private var request: Request? = null
    private var startedIn = 0
    private var writing: Job? = null

    /** The last words it typed, while they are still there. */
    private var typed: String? = null
    val canUndo get() = typed?.let { box.before().endsWith(it) } == true

    /** What it typed last, while [canUndo]. */
    val lastTyped get() = typed?.takeIf { canUndo }

    fun tap() = when (val state = now.value) {
        State.Idle -> listen(isRaw.value)
        is State.Listening -> finish(state.isRaw)
        is State.Kept -> send(state.isRaw)
        is State.Writing -> Unit
    }

    /** Raw, whatever the options say. */
    fun hold() {
        if (now.value == State.Idle) listen(isRaw = true)
    }

    /** ✕: stops listening and sends nothing, or drops what is kept. */
    fun cancel() {
        when (now.value) {
            is State.Listening -> recorder.cancel()
            is State.Kept -> kept = null
            else -> return
        }
        now.value = State.Idle
    }

    private fun listen(isRaw: Boolean) {
        if (!recorder.start()) return
        startedIn = box.id
        request = Request(isRaw, language.value)
        now.value = State.Listening(isRaw)
    }

    private fun finish(isRaw: Boolean) {
        kept = recorder.stop() ?: return run { now.value = State.Idle }
        send(isRaw)
    }

    private fun send(isRaw: Boolean) {
        val recording = kept ?: return
        val request = request ?: return
        now.value = State.Writing(isRaw)
        writing = scope.launch {
            when (val written = writer.write(recording, request)) {
                is Written.Text -> {
                    kept = null
                    now.value = State.Idle
                    if (box.id == startedIn) put(written.text) // never into another box: the phone's History has it
                }
                Written.PhoneAway -> now.value = State.Kept(isRaw, Why.PHONE_AWAY)
                is Written.Failed -> now.value = State.Kept(isRaw, Why.FAILED, written.message)
            }
        }
    }

    private fun put(text: String) {
        val before = box.before()
        val words = if (before.isNotEmpty() && !before.last().isWhitespace()) " $text" else text
        box.type(words)
        typed = words
    }

    fun undo() {
        val words = typed?.takeIf { canUndo } ?: return
        box.delete(words.length)
        typed = null
    }

    /** The last word, and the spaces after it. */
    fun deleteWord() {
        val before = box.before()
        val end = before.trimEnd().length
        val start = before.lastIndexOf(' ', end - 1) + 1
        box.delete(before.length - start.coerceAtMost(end))
        typed = null
    }

    fun space() {
        box.type(" ")
        typed = null
    }

    /** The spoken language, then each language to write in, and round again. */
    fun nextLanguage() {
        val all = listOf(null) + WritingLanguage.entries
        language.value = all[(all.indexOf(language.value) + 1) % all.size]
    }
}
