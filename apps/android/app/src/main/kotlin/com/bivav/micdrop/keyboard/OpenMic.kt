package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.Heard
import java.io.IOException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/**
 * The microphone, for as long as it is wanted. Nobody opens or closes it: it is only told whether it is wanted, as often as anybody
 * likes, and one task brings it there, a step at a time. So fast changes can't overtake each other, and as every step has a time
 * limit, none can leave it open or keep it closed.
 */
class OpenMic(
    private val recorder: Recorder,
    private val scope: CoroutineScope,
    /** Milliseconds on a clock that never jumps. */
    private val uptime: () -> Long,
    /** What tells a voice from other sounds: a new one each time, which gets the sound where it comes in. */
    private val makeEar: () -> (sound: ByteArray) -> List<Heard>,
) {
    var isWanted = false
        set(new) {
            if (new == field) return
            field = new
            go()
        }
    var isOpen = false
        private set(new) {
            if (new == field) return
            field = new
            onChange()
        }

    var onChange: () -> Unit = {}

    /** As it comes, in turn, and what was heard in it. */
    var onSound: (ByteArray, List<Heard>) -> Unit = { _, _ -> }

    /** It isn't wanted any more: it couldn't be opened ([never]), or somebody else has it. */
    var onEnd: (never: Boolean) -> Unit = {}

    /** What has to be over before it opens. */
    var waits: suspend () -> Unit = {}

    private var work: Job? = null
    private var recording: Recording? = null

    /** From before it opens until it has closed. */
    private var holds = false

    /** Goes up each time it opens: what comes late from an earlier time is ignored. */
    private var round = 0
    private var heardAt = 0L
    private var tries = 0
    private var opensAgain = false

    /** Until somebody else can have it. It has to be unwanted by then. */
    suspend fun released() {
        while (holds) delay(20)
    }

    private fun go() {
        if (work != null) return
        work = scope.launch {
            while (isWanted != isOpen || opensAgain) {
                if (isOpen) close() else if (isWanted) open() else opensAgain = false
            }
            work = null // nothing waits between the last look and this
        }
    }

    private suspend fun open() {
        opensAgain = false
        waits()
        if (!isWanted) return
        holds = true
        val mine = ++round
        val ear = makeEar()
        val opening = scope.async {
            try {
                recorder.listen(
                    onSound = { sound -> ear(sound).let { heard -> scope.launch { if (mine == round) take(sound, heard) } } },
                    onStopped = { if (mine == round) end(never = false) },
                )
            } catch (_: IOException) {
                null
            }
        }
        val opened = withTimeoutOrNull(OPENS) { opening.await() }
        if (opened == null) {
            round++
            scope.launch { opening.await()?.stop() } // should it still come
            holds = false
            return end(never = true)
        }
        recording = opened
        heardAt = uptime()
        isOpen = true
    }

    private suspend fun close() {
        round++
        val last = recording
        recording = null
        isOpen = false
        val closing = scope.launch { last?.stop() }
        withTimeoutOrNull(CLOSES) { closing.join() }
        holds = false
    }

    private fun end(never: Boolean) {
        if (!isWanted) return
        isWanted = false
        tries = 0
        onEnd(never)
    }

    private fun take(sound: ByteArray, heard: List<Heard>) {
        if (!isOpen || !isWanted) return
        if (sound.any { it != 0.toByte() }) { // a microphone always hears a little
            heardAt = uptime()
            tries = 0
        }
        onSound(sound, heard)
    }

    /** Now and then: whether sound still comes. When nothing at all does, it is opened again, and after a few times given up. */
    fun check() {
        if (!isOpen || !isWanted || opensAgain || uptime() - heardAt <= SILENCE) return
        tries++
        if (tries >= MOST_TRIES) return end(never = true)
        opensAgain = true
        go()
    }

    private companion object {
        const val OPENS = 5000L
        const val CLOSES = 3000L
        const val SILENCE = 3000L
        const val MOST_TRIES = 3
    }
}
