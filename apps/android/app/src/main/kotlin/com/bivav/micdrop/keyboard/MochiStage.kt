package com.bivav.micdrop.keyboard

import android.view.Choreographer
import android.view.View
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.mochi.MochiDrop
import com.bivav.micdrop.mochi.MochiSeat
import com.bivav.micdrop.mochi.MochiView
import com.bivav.micdrop.mochi.Thud
import com.bivav.micdrop.mochi.WaveMotion
import kotlin.concurrent.thread
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import com.bivav.micdrop.mochi.Look as MochiLook

/**
 * Moves the wave while it listens, and Mochi: a tap on the mic drops it into its button, where it sits while it listens. When the
 * dictation is done, it drops from there onto the keys, which work under it. It is only in [keyboard] for as long as there is
 * something to see. The same as MochiStage on the iPhone.
 *
 * When the keyboard opens on the mic, [MicFirstStage] has Mochi instead, and this one stands aside ([standsAside]).
 */
class MochiStage(
    private val keyboard: KeyboardView,
    private val look: Look,
    private val state: KeyboardState,
    private val mic: MicButton,
    private val grid: KeyGridView,
    private val motion: WaveMotion,
    private val feedback: Feedback,
    /** Another stage has Mochi now. */
    private val standsAside: () -> Boolean = { false },
) : Choreographer.FrameCallback {
    private enum class Phase { AWAY, STARTING, LISTENING, DROPPED }

    /** It comes and then sits there, drops onto the keys, or gets small until it is gone. */
    private enum class Way { COMES, DROPS, LEAVES }

    /** Takes no touches: they go to the keys. */
    private inner class Friend : MochiView(look.context) {
        /** Nothing of it yet. The graphics chip needs a moment to learn how to draw it, and the mic is there until then. */
        fun warmUp() = pose(MochiLook(opacity = 0f), width / 2f, height / 2f, look.px(Design.Size.mochiSeat), motion::level)
    }

    private var phase = Phase.AWAY
    private var mochi: Friend? = null
    private var isMoving = false

    /** Null until it can be drawn. */
    private var way: Way? = null
    private var path: MochiDrop? = null

    /** The keyboard is on the screen. Closed, nothing moves, and nobody hears it land. */
    var isShown = true
        set(value) {
            field = value
            if (!value) goAway()
        }

    // In seconds: when it came, when it went on its way, and the last picture.
    private var cameAt = 0.0
    private var beganAt = 0.0
    private var last = 0.0
    private var landed = 0

    /** The seat as it was when it came. */
    private var satAt = 0.0
    private var awake = 0.0


    // Where it was in the last picture, in dp.
    private var x = 0.0
    private var y = 0.0
    private var lean = MochiSeat.LEAN
    private var thud: Thud? = null
    private var isThudMade = false

    /** Runs again when the status changes, and when the keyboard comes to the screen. */
    fun follow() {
        if (!keyboard.isAttachedToWindow) return
        if (standsAside()) return run { if (phase != Phase.AWAY || mochi != null) goAway() }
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
            Phase.AWAY -> if (way == Way.COMES && !MochiView.isStill) begin(Way.LEAVES, null) else goAway()
            Phase.STARTING, Phase.LISTENING -> {
                prepare()
                if (way == Way.DROPS || way == Way.LEAVES) come()
                if (isMoving) return
                isMoving = true
                Choreographer.getInstance().postFrameCallback(this)
            }
            Phase.DROPPED -> {
                if (MochiView.isStill || way != Way.COMES) return goAway()
                val drop = drop(x, y, lean)
                begin(Way.DROPS, drop)
                mochi?.translationZ = 1f // in front of the keys
                if (!state.isBare) grid.shake(drop, beganAt)
            }
        }
    }

    private fun prepare() {
        // Below the keys, so that their bubbles rise over it
        if (mochi == null) mochi = Friend().also {
            it.onPicture = mic::waveMoved
            keyboard.addView(it, keyboard.indexOfChild(grid))
        }
        if (isThudMade || MochiView.isStill) return
        isThudMade = true
        val again = drop(seatX, seatY, MochiSeat.LEAN).again
        thread { Thud(again).let { made -> keyboard.post { if (isThudMade) thud = made else made.close() } } }
    }

    private fun dp(px: Float) = (px / look.px(1f)).toDouble()
    private val seatX get() = MochiSeat.x(dp(mic.right.toFloat()))
    private val seatY get() = MochiSeat.y(dp((mic.parent as View).y + mic.top + mic.height / 2f))

    /**
     * From where it is onto the lowest row. In dp, from the top left of the keyboard. Without keys there is nothing to land on: it
     * falls out of the keyboard, and is heard below.
     */
    private fun drop(x: Double, y: Double, lean: Double): MochiDrop {
        val up = dp(mochi?.translationY ?: 0f) // the bar has moved since it came, and it with that
        if (state.isBare) return MochiDrop(x, y, x - 34, dp(keyboard.height.toFloat()) + 60 - up, hop = 110.0, firstLean = lean)
        val row = grid.height / Design.Size.keyRows
        return MochiDrop(x, y, dp(keyboard.width * 0.6f), dp(grid.bottom - row / 2) + 4 - up, firstLean = lean)
    }

    private fun come() {
        mochi?.translationY = 0f
        satAt = seatY
        begin(Way.COMES, MochiSeat.fall(seatX, satAt))
        cameAt = beganAt
        awake = 0.0
        mochi?.translationZ = 0f
        mic.showsSign(false)
    }

    /** The bar has moved: the keys of a keyboard without keys come or go. Its picture goes along at once, not with the next one. */
    fun barMoved() {
        if (way == Way.COMES) mochi?.translationY = look.px((seatY - satAt).toFloat())
    }

    private fun begin(way: Way, path: MochiDrop?) {
        this.way = way
        this.path = path
        landed = 0
        beganAt = MochiView.now()
    }

    private fun goAway() {
        isMoving = false
        Choreographer.getInstance().removeFrameCallback(this)
        mochi?.let(keyboard::removeView)
        mochi = null
        if (way != null) mic.showsSign(true)
        way = null
        path = null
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
        val isStill = MochiView.isStill
        if (isStill) Choreographer.getInstance().postFrameCallbackDelayed(this, STILL) else Choreographer.getInstance().postFrameCallback(this)
        val now = MochiView.now()
        val isCalm = !isStill && isCalm(now)
        if (!isStill) {
            motion.step(state.voice.toDouble(), now)
            if (!isCalm) mic.waveMoved() // else with Mochi's next picture
        }
        if (isCalm && now - last < MochiView.CALM) return
        val passed = min(0.05, now - last)
        last = now
        val mochi = mochi ?: return
        if (way == null) {
            if (!mochi.isDrawn) return run { mochi.warmUp() }
            come()
        }
        when (way) {
            Way.COMES -> sit(mochi, now, passed, isStill)
            Way.DROPS -> fall(mochi, now - beganAt)
            Way.LEAVES -> leave(mochi, now)
            null -> Unit
        }
    }

    /** It landed in the button, and is awake if it listens: now it only sways and looks around. */
    private fun isCalm(now: Double): Boolean {
        val lands = path?.end ?: return false
        return way == Way.COMES && now - cameAt > lands && awake == if (phase == Phase.LISTENING) 1.0 else 0.0
    }

    /** It comes in from above, and sits there. */
    private fun sit(mochi: Friend, now: Double, passed: Double, isStill: Boolean) {
        val age = now - cameAt
        if (phase == Phase.LISTENING) awake = if (isStill) 1.0 else min(1.0, awake + passed / WAKES)
        val path = path
        if (path == null || isStill) {
            place(seatX, satAt, MochiSeat.LEAN)
            draw(mochi, MochiLook(time = 1f, awake = awake.toFloat()), Design.Size.mochiSeat.toDouble()) { 0.0 }
            return
        }
        val at = path.at(age)
        val sits = ((age - path.end) / 0.5).coerceIn(0.0, 1.0)
        place(at.x, at.y, at.lean + sits * 0.05 * sin(age * 1.4)) // it sways a little
        val sees = MochiLook(
            time = age.toFloat(),
            awake = awake.toFloat(),
            eyesX = (0.8 * sin(age * 0.9) * sin(age * 0.35)).toFloat(),
            eyesY = (0.4 * sin(age * 0.6 + 1)).toFloat(),
            phase = motion.phase.toFloat(),
            squash = at.squash.toFloat(),
        )
        draw(mochi, sees, Design.Size.mochiSeat.toDouble())
    }

    private fun fall(mochi: Friend, since: Double) {
        val drop = path ?: return goAway()
        while (landed < drop.hits.size && drop.hits[landed].time <= since) {
            if (landed == 0) thud?.play() // the bounce is in that sound
            feedback.thud(isFirst = landed == 0)
            landed++
        }
        val out = ((since - drop.end - STAYS_LYING) / FADES).coerceIn(0.0, 1.0)
        if (out >= 1) return goAway()
        val at = drop.at(since)
        place(at.x, at.y, at.lean)
        val grown = 1 - (1 - min(1.0, since / 0.16)).pow(3)
        val happy = MochiLook(
            time = since.toFloat(),
            awake = (awake * max(0.0, 1 - since / 0.12)).toFloat(),
            phase = motion.phase.toFloat(),
            gone = max(since, 0.001).toFloat(), // it closes its eyes happily
            opacity = (1 - out).toFloat(),
            squash = at.squash.toFloat(),
        )
        draw(mochi, happy, (Design.Size.mochiSeat + (1.12 * Design.Size.mochiDrop - Design.Size.mochiSeat) * grown) * (1 - 0.25 * out))
    }

    private fun leave(mochi: Friend, now: Double) {
        val part = (now - beganAt) / LEAVES
        if (part >= 1) return goAway()
        val small = MochiLook(time = (now - cameAt).toFloat(), awake = awake.toFloat(), phase = motion.phase.toFloat())
        draw(mochi, small, Design.Size.mochiSeat * (1 - part * part))
    }

    private fun place(x: Double, y: Double, lean: Double) {
        this.x = x
        this.y = y
        this.lean = lean
    }

    /** Where it is now. [size]: half of its width, in dp. */
    private fun draw(mochi: Friend, moment: MochiLook, size: Double, voice: (Double) -> Double = motion::level) {
        moment.lean = lean.toFloat()
        mochi.pose(moment, look.px(x.toFloat()), look.px(y.toFloat()), look.px(size.toFloat()), voice)
    }

    private companion object {
        /** In seconds. */
        const val STAYS_LYING = 0.35
        const val FADES = 0.28
        const val WAKES = 0.25
        const val LEAVES = 0.16

        /** Milliseconds from one picture to the next while nothing moves. */
        const val STILL = 100L
    }
}
