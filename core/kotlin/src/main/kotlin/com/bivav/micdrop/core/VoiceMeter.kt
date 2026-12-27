package com.bivav.micdrop.core

import kotlin.math.log10

/**
 * How strongly somebody speaks: how far they stand out from the room, up to the loudest they were. A fixed limit would take
 * a soft voice for silence, and nobody knows how loud a voice arrives. In decibels, ten levels a second.
 */
public class VoiceMeter {
    private var room: Float? = null
    private var loudest = Float.NEGATIVE_INFINITY

    /** 0 to 1 for the next level of the recorder. 0 is what it says before the microphone gave anything. */
    public fun strength(rms: Float): Float {
        if (rms <= 0f) return 0f
        val level = maxOf(SILENCE, 20 * log10(rms))
        val room = minOf(level, (room ?: level) + RISE)
        val start = room + ABOVE
        this.room = room
        loudest = maxOf(level, loudest - FALL)
        return ((level - start) / maxOf(LEAST, loudest - start)).coerceIn(0f, 1f)
    }

    private companion object {
        /** Below that nothing is a voice. */
        const val SILENCE = -66f

        /** The noise of a room goes up and down by less. */
        const val ABOVE = 6f

        /** From there to a strong voice, so that a whisper isn't one. */
        const val LEAST = 12f

        /** The quietest is between two words. Both come back slowly, for when the room or the voice changes. */
        const val RISE = 0.15f
        const val FALL = 0.2f
    }
}
