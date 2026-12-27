package com.bivav.micdrop.keyboard

import android.view.Choreographer
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.mochi.MochiDrop
import com.bivav.micdrop.mochi.MochiView
import com.bivav.micdrop.mochi.Thud
import com.bivav.micdrop.mochi.WaveMotion
import kotlin.concurrent.thread
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import com.bivav.micdrop.mochi.Look as MochiLook

/**
 * Moves the wave while it listens. When a dictation is done, Mochi drops out of the mic onto the keys, which work under it.
 * It is only in [keyboard] for as long as there is something to see. The same as MochiStage on the iPhone.
 */
class MochiStage(
    private val keyboard: KeyboardView,
    private val look: Look,
    private val state: KeyboardState,
    private val mic: MicButton,
    private val grid: KeyGridView,
    private val motion: WaveMotion,
    private val feedback: Feedback,
) : Choreographer.FrameCallback {
    private enum class Phase { AWAY, STARTING, LISTENING, DROPPED }

    /** Takes no touches: they go to the keys. */
    private inner class Falling : MochiView(look.context) {
        /** The graphics chip needs a moment to learn how to draw it: while it listens, not when it drops. */
        override fun isReady() = run { isHidden = hide() }

        /** False when it is still busy with the picture before. */
        fun hide(): Boolean = pose(MochiLook(opacity = 0f), width / 2f, height / 2f, size, motion::level)
    }

    private val size = look.px(Design.Size.mochiDrop)
    private var phase = Phase.AWAY
    private var mochi: Falling? = null
    private var isMoving = false

    /** Nothing of the last drop is left to see. */
    private var isHidden = false

    /** The keyboard is on the screen. Closed, nothing moves, and nobody hears it land. */
    var isShown = true
        set(value) {
            field = value
            if (!value) goAway()
        }
    private var drop: MochiDrop? = null
    private var droppedAt = 0.0
    private var landed = 0
    private var thud: Thud? = null
    private var isThudMade = false

    /** Runs again when the status changes. */
    fun follow() {
        val status = state.status.value
        val new = when {
            !isShown -> Phase.AWAY
            status.mic is Mic.Recording -> Phase.LISTENING
            status.mic == Mic.Processing -> if (phase == Phase.LISTENING || phase == Phase.DROPPED) Phase.DROPPED else Phase.AWAY
            status.isStarting -> Phase.STARTING
            else -> if (phase == Phase.DROPPED) Phase.DROPPED else Phase.AWAY
        }
        if (new == phase) return
        phase = new
        when (new) {
            Phase.AWAY -> goAway()
            Phase.STARTING, Phase.LISTENING -> {
                if (drop != null) {
                    drop = null
                    isHidden = false
                    mic.showsSign(true)
                }
                if (MochiView.isStill || !keyboard.isAttachedToWindow) return
                prepare()
                if (isMoving) return
                isMoving = true
                Choreographer.getInstance().postFrameCallback(this)
            }
            Phase.DROPPED -> {
                if (MochiView.isStill || mochi?.isDrawn != true) return goAway()
                val drop = nextDrop()
                this.drop = drop
                landed = 0
                droppedAt = MochiView.now()
                mic.showsSign(false)
                grid.shake(drop, droppedAt, keyboard.above)
            }
        }
    }

    private fun prepare() {
        if (mochi == null) mochi = Falling().also(keyboard::addView)
        if (isThudMade) return
        isThudMade = true
        val again = nextDrop().again
        thread { Thud(again).let { made -> keyboard.post { if (isThudMade) thud = made else made.close() } } }
    }

    /** In dp, from the top left of the strip: out of the mic, onto the lowest row. */
    internal fun nextDrop(): MochiDrop {
        fun dp(px: Float) = (px / look.px(1f)).toDouble()
        val row = grid.height / Design.Size.keyRows
        return MochiDrop(
            dp(mic.right.toFloat()) - Design.Size.stripMic / 2, dp(mic.top + mic.height / 2f) - 1.5,
            dp(keyboard.width * 0.6f), dp(grid.bottom - keyboard.above - row / 2) + 4,
        )
    }

    private fun goAway() {
        isMoving = false
        Choreographer.getInstance().removeFrameCallback(this)
        mochi?.let(keyboard::removeView)
        mochi = null
        if (drop != null) mic.showsSign(true)
        drop = null
        phase = Phase.AWAY
    }

    /** The keyboard's view goes. */
    fun close() {
        goAway()
        thud?.close()
        thud = null
        isThudMade = false
    }

    override fun doFrame(nanos: Long) {
        if (!isMoving) return
        Choreographer.getInstance().postFrameCallback(this)
        val now = MochiView.now()
        motion.step(state.voice.toDouble(), now)
        mic.waveMoved()
        val drop = drop
        if (drop == null) {
            if (!isHidden) isHidden = mochi?.hide() ?: true
            return
        }
        val since = now - droppedAt
        while (landed < drop.hits.size && drop.hits[landed].time <= since) {
            if (landed == 0) thud?.play() // the bounce is in that sound
            feedback.thud(isFirst = landed == 0)
            landed++
        }
        val out = ((since - drop.end - STAYS_LYING) / FADES).coerceIn(0.0, 1.0)
        if (out >= 1) return goAway()
        val at = drop.at(since)
        // It comes out of the mic's sign, which is smaller
        val grown = 1 - (1 - min(1.0, since / 0.16)).pow(3)
        mochi?.pose(
            MochiLook(
                time = since.toFloat(),
                lean = at.lean.toFloat(),
                awake = max(0.0, 1 - since / 0.12).toFloat(),
                phase = motion.phase.toFloat(),
                gone = max(since, 0.001).toFloat(), // it closes its eyes happily
                opacity = (min(1.0, since / 0.05) * (1 - out)).toFloat(),
                squash = at.squash.toFloat(),
            ),
            look.px(at.x.toFloat()), look.px(at.y.toFloat()), size * ((0.55 + 0.57 * grown) * (1 - 0.25 * out)).toFloat(), motion::level,
        )
    }

    private companion object {
        /** In seconds. */
        const val STAYS_LYING = 0.35
        const val FADES = 0.28
    }
}
