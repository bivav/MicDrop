package com.bivav.micdrop.mochi

import android.content.Context
import android.view.Choreographer
import android.view.HapticFeedbackConstants
import android.view.View
import kotlin.concurrent.thread
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

/**
 * Mochi, alive: it wakes up, breathes, blinks and looks around, and leans and looks where the phone is turned. [drop] drops it,
 * with the Mac's sound, and it gets up again. Moves as the iPhone's MochiFriend.swift does.
 */
class MochiFriend(context: Context) : MochiView(context), Choreographer.FrameCallback {
    /** Half of its width, and the middle of its head, in pixels. */
    var size = 0f
    var headX = 0f
    var headY = 0f

    /** Where the phone is turned: to the right and down, -1..1. */
    var turned: () -> Pair<Float, Float> = { 0f to 0f }

    private val voice = WaveMotion()
    private val fall = Fall(floor = 2.05)
    private var thud: Thud? = null
    private var speaksUntil = 0.0
    private var bornAt = 0.0
    private var droppedAt: Double? = null
    private var hits = 0
    private var last = 0.0
    private var isMoving = false

    /** Says something for so many [seconds]. */
    fun say(seconds: Double) {
        speaksUntil = now() + seconds
    }

    fun drop() {
        if (droppedAt != null) return
        if (isStill) {
            thud?.play()
            return
        }
        droppedAt = now()
        hits = 0
        restart()
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        bornAt = now()
        thread { Thud(fall.bounce).let { made -> post { if (isAttachedToWindow) thud = made else made.close() } } }
        restart()
    }

    override fun onDetachedFromWindow() {
        stop()
        thud?.close()
        thud = null
        super.onDetachedFromWindow()
    }

    override fun onWindowVisibilityChanged(visibility: Int) {
        super.onWindowVisibilityChanged(visibility)
        if (visibility == View.VISIBLE) restart() else stop()
    }

    override fun isReady() = draw(now())

    /** Only moves while it can be seen. */
    private fun restart() {
        stop()
        if (isStill) return draw(now())
        isMoving = true
        Choreographer.getInstance().postFrameCallback(this)
    }

    private fun stop() {
        isMoving = false
        Choreographer.getInstance().removeFrameCallback(this)
    }

    override fun doFrame(nanos: Long) {
        if (!isMoving) return
        Choreographer.getInstance().postFrameCallback(this)
        // Breathing needs fewer pictures than falling.
        val now = now()
        if (droppedAt == null && now - last < 0.028) return
        last = now
        draw(now)
    }

    private fun draw(now: Double) {
        val age = now - bornAt
        val look = Look(time = 1f)
        var x = 0.0
        var y = 0.0
        if (!isStill) {
            look.time = age.toFloat()
            look.awake = ((age - 0.35) / 0.35).coerceIn(0.0, 1.0).toFloat()
            // It looks somewhere, stays a while, and looks somewhere else, and where the phone is turned.
            val (right, down) = turned()
            val much = min(1f, hypot(right, down) * 1.6f)
            look.eyesX = (sin(age * 0.55) * sin(age * 0.21)).toFloat() * (1 - much) + right * 1.5f * much
            look.eyesY = (0.5 * sin(age * 0.37 + 1)).toFloat() * (1 - much) - down * 1.5f * much
            look.lean = (0.05 * sin(age * 0.9)).toFloat() - right * 0.22f
        }
        voice.step(if (isStill) 0.0 else loudness(now), now)
        look.phase = voice.phase.toFloat()
        droppedAt?.let { start ->
            val t = now - start
            val up = (t - fall.end - LIES) / RISES
            val at = fall.at(min(t, fall.end))
            if (up >= 1) {
                droppedAt = null
            } else {
                // Up again with a small jump, past the place where it was and back.
                val back = if (up <= 0) 0.0 else 1 + 2.2 * (up - 1).pow(3) + 1.2 * (up - 1).pow(2)
                x = at.x * (1 - back)
                y = at.y * (1 - back)
                look.lean = (at.lean * (1 - back)).toFloat()
                look.squash = at.squash.toFloat()
                look.eyesX = 0f
                look.eyesY = 0f
                if (up < 0.35) look.gone = max(t, 0.001).toFloat() // its eyes closed, happily
            }
            if (hits == 0 && t >= fall.landing) {
                hits = 1
                thud?.play()
                performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
            } else if (hits == 1 && t >= fall.landing + fall.bounce) {
                hits = 2
                performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
            }
        }
        pose(look, headX + (x * size).toFloat(), headY - (y * size).toFloat(), size, voice::level)
    }

    /** Syllables, a little louder and quieter. */
    private fun loudness(now: Double): Double {
        val left = speaksUntil - now
        if (left <= 0 || droppedAt != null) return 0.0
        return 0.35 + 0.5 * abs(sin(now * 9.5) * cos(now * 3.1)) * min(1.0, left * 5)
    }

    private companion object {
        /** How long it lies there, and how long it takes to get up. */
        const val LIES = 0.55
        const val RISES = 0.62
    }
}
