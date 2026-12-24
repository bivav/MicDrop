package com.bivav.micdrop.core

import kotlin.math.hypot

/**
 * Tells a swipe from a tap that slid. One per finger. Distances are in key widths, times in seconds.
 *
 * A swipe goes at least a key away, soon after touching down. Right after a tapped letter it has to go farther, so that
 * typing fast with two thumbs never turns into one. [lastLetter]: when the last letter was tapped.
 */
public class SwipeDetector(private val start: Point, private val startTime: Double, private val lastLetter: Double?) {
    private var wentFast = false
    private var farthest = 0f

    public var isSwipe: Boolean = false
        private set

    /** The finger moved. True once it is a swipe, and from then on. */
    public fun move(point: Point, time: Double): Boolean {
        if (isSwipe) return true
        farthest = maxOf(farthest, hypot(point.x - start.x, point.y - start.y))
        val held = time - startTime
        if (farthest >= DISTANCE && held <= TIME) wentFast = true
        if (!wentFast) return false
        val eased = if (lastLetter == null) 1.0 else ((time - lastLetter) / SETTLING).coerceIn(0.0, 1.0)
        val needed = DISTANCE_AFTER_LETTER + (DISTANCE - DISTANCE_AFTER_LETTER) * eased.toFloat()
        isSwipe = farthest >= needed && held >= TIME_AFTER_LETTER * (1 - eased)
        return isSwipe
    }

    private companion object {
        const val DISTANCE = 1f
        const val TIME = 0.5

        /** Just after a letter: 6 key widths and 0.3 s, easing to the normal limits over 0.5 s. */
        const val DISTANCE_AFTER_LETTER = 6f
        const val TIME_AFTER_LETTER = 0.3
        const val SETTLING = 0.5
    }
}
