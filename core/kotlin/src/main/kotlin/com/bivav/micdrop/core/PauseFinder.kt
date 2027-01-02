package com.bivav.micdrop.core

import kotlin.math.max
import kotlin.math.min

/**
 * Finds where somebody begins to talk, and where they pause. [SoundEar] tells what the sound is; how loud it is only tells who talks
 * from a television in the back.
 */
public class PauseFinder {
    public enum class Moment { NOTHING, VOICE, PAUSE }

    private class Answer(val at: Double, val speech: Double, val level: Float)

    public var isTalking: Boolean = false
        private set
    private val recent = ArrayDeque<Answer>()

    /** How loud the one who talks is. Remembered from one sentence to the next. */
    private var voice = -160f
    private var lastSpeech = 0.0
    private var lastVoice = 0.0
    private var lastSoft = 0.0

    /** What came before this was written already. */
    private var from = 0.0

    /** Not waiting for the pause. */
    public fun end() {
        isTalking = false
        from = (recent.lastOrNull()?.at ?: 0.0) + 0.5
    }

    public fun hear(heard: Heard): Moment {
        val now = heard.at
        val level = heard.level
        val passed = (now - (recent.lastOrNull()?.at ?: now)).coerceIn(0.0, 1.0).toFloat()
        recent.addLast(Answer(now, heard.speech, level))
        recent.removeAll { now - it.at > 5 }
        // The softest moment of the last seconds. Nobody talks for that long without one
        val room = max(-70f, recent.minOf { it.level })
        val loudest = recent.filter { now - it.at < 0.5 }.maxOf { it.level }
        voice -= passed * (if (isTalking) 1f else 0.2f)
        val least = max(room + (if (isTalking) STILL_ABOVE else ABOVE), voice - BEHIND)
        if (!isTalking) {
            if (recent.takeLast(3).count { it.at > from && it.speech >= BEGINS } < 2 || loudest <= least) return Moment.NOTHING
            isTalking = true
            voice = max(voice, loudest)
            lastSpeech = now
            lastVoice = now
            lastSoft = now
            return Moment.VOICE
        }
        voice = max(level, voice)
        if (heard.speech >= GOES_ON && loudest > least) {
            lastSpeech = now
            lastVoice = max(lastVoice, now - ECHO)
        }
        // The s at the end of "Thanks" doesn't sound like speech by itself
        if (level > least && now - lastSpeech < 0.25) lastVoice = now
        if (level <= least) lastSoft = now
        val quiet = now - lastVoice
        // Something just became loud: the next answers tell whether it is the next word
        val mayGoOn = now - lastSoft > 0.05 && quiet < PAUSE + 0.4
        if (quiet < PAUSE - 0.01 || mayGoOn) return Moment.NOTHING
        isTalking = false
        return Moment.PAUSE
    }

    public companion object {
        /** In seconds. Quiet for this long: what was said until then is written. */
        public const val PAUSE: Double = 1.0

        /** Every answer is about the last half second, so the end of a word is heard in it for this much longer. */
        private const val ECHO = 0.35

        /** How sure it has to be that this is speech: to begin, and in the middle of it. */
        private const val BEGINS = 0.45
        private const val GOES_ON = 0.42

        /** This much louder than the room (dB). This far behind the one who talks, it is somebody else. */
        private const val ABOVE = 6f
        private const val STILL_ABOVE = 4f
        private const val BEHIND = 15f
    }
}

/** Finds a whistle. It presses Return, and what is sent can't be taken back, so it has to be sure: a phone that rings isn't one. */
public class WhistleFinder {
    private class Answer(val at: Double, val whistle: Double, val level: Float)

    private val recent = ArrayDeque<Answer>()
    private var isOver = true
    private var without = 0

    /** What came before this belongs to the last one. */
    private var from = 0.0

    /** True once for every whistle, about as soon as it is one. */
    public fun hear(heard: Heard): Boolean {
        val now = heard.at
        recent.addLast(Answer(now, heard.whistle, heard.level))
        recent.removeAll { now - it.at > 3 }
        without = if (heard.whistle < 0.3) without + 1 else 0
        if (!isOver && without >= REST) {
            isOver = true
            from = now
        }
        val newest = recent.filter { now - it.at < 0.45 }
        val whistles = newest.filter { it.at > from }.map { it.whistle }
        if (!isOver || whistles.count { it >= LIKELY } < 2 || whistles.none { it >= SURE }) return false
        if (newest.maxOf { it.level } <= recent.minOf { it.level } + ABOVE) return false
        isOver = false
        return true
    }

    private companion object {
        const val SURE = 0.8
        const val LIKELY = 0.7
        const val ABOVE = 6f

        /**
         * This often without one, and the next counts again. Every answer is about the last half second, so a tune is one whistle as
         * long as its notes are closer together than that. Whoever whistles once more has waited longer.
         */
        const val REST = 3
    }
}
