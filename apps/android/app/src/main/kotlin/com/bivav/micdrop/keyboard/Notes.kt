package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.HistoryStore
import com.bivav.micdrop.core.generated.Strings
import java.io.IOException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** Voice notes that were shared to MicDrop, above the keys: see `shared/features/voice-notes.md`. They stay in History. */
class Notes(
    private val state: KeyboardState,
    private val history: HistoryStore,
    private val scope: CoroutineScope,
    private val files: CoroutineDispatcher,
    private val now: () -> Long,
    /** Writes these down, and has [read] called after each. */
    private val write: (List<String>) -> Unit,
    private val isBeingWritten: (String) -> Boolean,
) {
    /** What is closed is saved before it is read again. */
    private val turn = Mutex()
    private var reading: Job? = null
    private var isOpen = false
    private var notes
        get() = state.notes.value
        set(value) { state.notes.value = value }

    /** The keyboard came up. */
    fun opened() {
        isOpen = true
        read()
    }

    /** It went away. They are there again the next time. */
    fun closed() {
        isOpen = false
        reading?.cancel()
    }

    /** Shows what History holds now. */
    fun read() {
        if (!isOpen) return
        reading?.cancel()
        reading = scope.launch {
            while (true) {
                notes = turn.withLock { withContext(files) { history.unreadVoiceNotes(now()) } }
                if (notes.none { it.status == DictationRecord.Status.PENDING && !isBeingWritten(it.id) }) return@launch
                delay(LOOK_AGAIN) // the app is writing it down
            }
        }
    }

    /** ✕ */
    fun close() {
        val closed = notes.map { it.id }.toSet()
        reading?.cancel()
        notes = emptyList()
        scope.launch {
            try {
                turn.withLock { withContext(files) { history.markRead(closed) } }
            } catch (_: IOException) {
                // The storage is full. It is back the next time, for as long as it is new.
            }
        }
    }

    fun retry() {
        val failed = notes.filter { it.hasFailed }.map { it.id }
        reading?.cancel()
        notes = notes.map { if (it.hasFailed) it.copy(status = DictationRecord.Status.PENDING) else it }
        write(failed)
    }

    companion object {
        private const val LOOK_AGAIN = 2000L

        val DictationRecord.hasFailed: Boolean get() = status == DictationRecord.Status.TRANSCRIBE_FAILED

        /** What they say, one below the other. */
        fun words(notes: List<DictationRecord>): String = notes.joinToString("\n\n", transform = ::words)

        private fun words(note: DictationRecord): String = when (note.status) {
            DictationRecord.Status.RECORDING, DictationRecord.Status.PENDING -> Strings.History.writing
            DictationRecord.Status.TRANSCRIBE_FAILED -> note.lastError?.let(Strings.History::failedWhy) ?: Strings.History.failed
            DictationRecord.Status.RAW_ONLY, DictationRecord.Status.DONE -> note.cleaned ?: note.raw ?: Strings.History.noText
            DictationRecord.Status.EMPTY -> Strings.History.nothingHeard
        }

        /** Above them. */
        fun title(notes: List<DictationRecord>): String =
            notes.singleOrNull()?.let { Strings.VoiceNote.length(Math.round(it.seconds).toInt()) } ?: Strings.VoiceNote.several
    }
}
