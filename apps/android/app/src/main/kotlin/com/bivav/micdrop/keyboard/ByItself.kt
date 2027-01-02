package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.Heard
import com.bivav.micdrop.core.HistoryStore
import com.bivav.micdrop.core.LiveSession
import com.bivav.micdrop.core.PauseFinder
import com.bivav.micdrop.core.WavFile
import com.bivav.micdrop.core.WhistleFinder
import java.io.IOException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Whether it listens by itself for words, and whether somebody is saying some. */
enum class Own { OFF, QUIET, TALKING }

/** What it listens for. */
data class Wish(val words: Boolean = false, val whistle: Boolean = false) {
    val isOn: Boolean get() = words || whistle
}

/**
 * Listens by itself, when that is turned on. After every pause what was said is handed on to be written, and it goes on listening. It
 * can also wait for a whistle, with the same microphone. Until someone talks nothing is kept, only the last moment is remembered: a
 * voice is noticed a little later than it begins.
 */
class ByItself(
    recorder: Recorder,
    private val history: HistoryStore,
    private val scope: CoroutineScope,
    private val files: CoroutineDispatcher,
    uptime: () -> Long,
    private val now: () -> Long,
    /** What tells a voice from other sounds. */
    makeEar: () -> (sound: ByteArray) -> List<Heard>,
) {
    /** A sentence, and the box it was said for. */
    class Said(
        val box: TextBox.Ident,
        /** In History, once all of it is there. Null when the storage is full. */
        val record: Deferred<DictationRecord?>,
    ) {
        var seconds = 0.0
    }

    var state = Own.OFF
        private set(new) {
            if (new == field) return
            field = new
            onChange()
        }

    /** The microphone is on, for words or for a whistle. */
    val isOpen: Boolean get() = mic.isOpen
    var wish = Wish()
        private set

    var onChange: () -> Unit = {}

    /** How loud it is, 0 to 1. */
    var onLevel: (Float) -> Unit = {}

    /** To be written. */
    var onSaid: (Said) -> Unit = {}
    var onWhistle: () -> Unit = {}

    /** The microphone went away ([never]: it couldn't be opened), and in the middle of words ([cut]). */
    var onEnd: (never: Boolean, cut: Boolean) -> Unit = { _, _ -> }

    /** Where the words go that begin now, and whether as they are said. */
    var begins: () -> Pair<TextBox.Ident, Boolean> = { TextBox.Ident(0, 0) to false }

    /** In seconds. Longer than this, it is written without a pause. */
    var longest = 120

    val mic = OpenMic(recorder, scope, uptime, makeEar)
    private var pauses = PauseFinder()
    private var whistles = WhistleFinder()
    private val before = ArrayDeque<ByteArray>()
    private var said: Said? = null

    /** On its way into the file. */
    private var sound = Channel<ByteArray>()

    init {
        mic.onSound = ::take
        mic.onChange = ::micChanged
        mic.onEnd = { never ->
            val cut = said != null
            wish(Wish())
            onEnd(never, cut)
        }
    }

    /** How it should be from now on. What is being said is still written when words aren't wanted any more. */
    fun wish(new: Wish) {
        if (new == wish) return
        if (!new.words) handOn()
        if (new.words && !wish.words) {
            pauses = PauseFinder()
            before.clear()
        }
        if (new.whistle && !wish.whistle) whistles = WhistleFinder()
        wish = new
        mic.isWanted = new.isOn
        showState()
    }

    /** Doesn't wait for the pause: what was said until now is written, and it goes on listening. */
    fun handOn() {
        if (said == null) return
        pauses.end()
        write()
    }

    private fun write() {
        val said = said ?: return
        end()
        onSaid(said)
    }

    /** Nothing stays of what is being said. */
    fun drop() {
        val said = said ?: return
        pauses.end()
        end()
        discard(said)
    }

    /** It isn't to be written. */
    fun discard(said: Said) {
        scope.launch {
            val record = said.record.await() ?: return@launch
            withContext(files) {
                try {
                    history.delete(record.id)
                } catch (_: IOException) {
                    // It stays in History.
                }
            }
        }
    }

    private fun end() {
        said = null
        sound.close()
        before.clear()
        showState()
    }

    private fun showState() {
        state = if (!mic.isOpen || !wish.words) Own.OFF else if (said == null) Own.QUIET else Own.TALKING
    }

    private fun micChanged() {
        if (mic.isOpen) {
            pauses = PauseFinder()
            whistles = WhistleFinder()
            before.clear()
        } else {
            handOn()
        }
        showState()
        onChange() // without words the state is the same
    }

    // Sound

    private fun take(piece: ByteArray, heard: List<Heard>) {
        if (wish.words) {
            val said = said
            if (said != null) {
                sound.trySend(piece)
                said.seconds += piece.size / BYTES
            } else {
                before.addLast(piece)
                while (before.sumOf { it.size } - before.first().size >= REMEMBERS) before.removeFirst()
            }
        }
        heard.forEach(::listen)
    }

    private fun listen(heard: Heard) {
        onLevel(heard.loudness)
        if (wish.words) {
            when (pauses.hear(heard)) {
                PauseFinder.Moment.VOICE -> begin()
                PauseFinder.Moment.PAUSE -> write()
                PauseFinder.Moment.NOTHING -> if ((said?.seconds ?: 0.0) > longest) handOn()
            }
        }
        if (wish.whistle && whistles.hear(heard)) onWhistle()
    }

    private fun begin() {
        if (said != null) return
        val (box, isRaw) = begins()
        val sound = Channel<ByteArray>(Channel.UNLIMITED)
        this.sound = sound
        said = Said(box, scope.async(files) { keep(sound, isRaw) }).also { said -> said.seconds = before.sumOf { it.size } / BYTES }
        for (piece in before) sound.trySend(piece)
        before.clear()
        showState()
    }

    /** Writes what is said into History while it is said, so that it is safe from the first word on. */
    private suspend fun keep(sound: Channel<ByteArray>, isRaw: Boolean): DictationRecord? = try {
        val record = history.begin("audio/wav", isRaw, now())
        WavFile(history.audioFile(record.id), LiveSession.RATE).use { file -> for (piece in sound) file.write(piece) }
        record
    } catch (_: IOException) {
        null
    }

    private companion object {
        /** In a second. */
        const val BYTES = 2.0 * LiveSession.RATE

        /** A second and a half, in bytes. */
        const val REMEMBERS = 3 * LiveSession.RATE
    }
}
