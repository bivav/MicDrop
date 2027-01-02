package com.bivav.micdrop.keyboard

import android.view.Choreographer
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.mochi.MochiDrop
import com.bivav.micdrop.mochi.MochiView
import com.bivav.micdrop.mochi.Thud
import com.bivav.micdrop.mochi.WaveMotion
import kotlin.concurrent.thread
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import com.bivav.micdrop.mochi.Look as MochiLook

/**
 * Mochi and the wave when the keyboard opens on the mic ([Status.opensOnMic]); [MochiStage] has them otherwise. Mochi lives in
 * the keyboard then: it sits in the key area while the big mic is there ([BigMicView], which draws its floor), and small in the
 * strip's mic on the keys. It goes from one to the other, listens where it is, and drops from there: onto its floor, or out of
 * the strip onto the keys as it always did. See `dictation.md`, Opens on the mic.
 */
class MicFirstStage(
    private val keyboard: KeyboardView,
    private val look: Look,
    private val state: KeyboardState,
    private val mic: MicButton,
    private val grid: KeyGridView,
    private val motion: WaveMotion,
    private val feedback: Feedback,
    /** The big mic, while the keyboard is on it: Mochi sits on its floor. */
    private val bigMic: () -> BigMicView?,
    /** The strip is there, with its mic. */
    private val stripShown: () -> Boolean,
) : Choreographer.FrameCallback {
    /** Takes no touches: they go to the keys. */
    private inner class Actor : MochiView(look.context) {
        /** The graphics chip needs a moment to learn how to draw it: early, not when it drops. */
        override fun isReady() {
            isPosed = false
            wake()
        }
    }

    /** Where Mochi lives now. */
    private enum class Home { NONE, STRIP, SEAT }

    private var mochi: Actor? = null
    private var isMoving = false

    /** The last picture is up and nothing about it changes until something happens. */
    private var isPosed = false

    /** The keyboard is on the screen. Closed, nothing moves, and nobody hears it land. */
    var isShown = true
        set(value) {
            field = value
            if (value) {
                justShown = true // it comes in again, from above, not from the strip
                seatedAt = MochiView.now()
                follow()
            } else {
                goAway()
            }
        }

    private var drop: MochiDrop? = null
    private var droppedFrom = Home.NONE
    private var droppedAt = 0.0
    private var landed = 0
    private var thud: Thud? = null
    private var thudFor = -1.0
    private var wasListening = false

    // Where it is: 0 in the strip, 1 on its seat, and on its way between them.
    private var big = 1.0
    private var moveFrom = 1.0
    private var moveTo = 1.0
    private var movedAt = -1.0
    private var seatedAt = 0.0
    private var poppedAt = -10.0

    // How it looks.
    private var awake = 0.0
    private var squash = 1.0
    private var last = 0.0

    /** What [BigMicView] draws under Mochi: its shadow, the spotlight, and where it lands. */
    val floor = Floor()

    class Floor {
        /** In dp from the top left of the keyboard. */
        var x = 0.0
        var high = 0.0
        var lying = 0.0
        var seen = 0.0

        /** 0 to 1. */
        var listens = 0.0
        var drop: MochiDrop? = null
        var droppedAt = 0.0

        /** Mochi can be drawn: else the big mic shows the mic in its place. */
        var isDrawn = false
    }

    /** The keyboard opens on the mic: Mochi is this stage's. */
    val isInCharge get() = state.status.value.opensOnMic

    private val opensOnMic get() = isInCharge && isShown

    private val home: Home
        get() = when {
            !opensOnMic -> Home.NONE
            state.screen.value == Screen.MIC -> Home.SEAT
            stripShown() -> Home.STRIP
            else -> Home.NONE
        }

    /** Runs again when the status changes. */
    fun follow() {
        if (!isShown || !isInCharge) return goAway()
        val status = state.status.value
        val listens = status.mic is Mic.Recording
        if (status.mic == Mic.Processing && wasListening) startDrop()
        if (status.mic != Mic.Processing && drop != null && status.isBusy) stopDrop() // a new one began
        wasListening = listens
        if (home != Home.NONE) prepare()
        if (status.isBusy) prepareThud()
        wake()
    }

    /** The screen changed: Mochi goes along to where it lives now. */
    fun moved(from: Screen, to: Screen, moves: Boolean) {
        if (!opensOnMic) return
        val now = MochiView.now()
        when {
            drop != null -> Unit // it is on its way down: it comes back once it has landed
            // Dropped and gone while it writes: it comes back where it lives now, once that's done.
            state.status.value.mic == Mic.Processing -> { big = if (to == Screen.MIC) 1.0 else 0.0; movedAt = -1.0 }
            to == Screen.MIC && from != Screen.MIC -> if (moves && !justShown && big < 0.5 && stripShownBefore) moveTo(1.0, now) else { big = 1.0; seatedAt = now; movedAt = -1.0 }
            to != Screen.MIC && from == Screen.MIC -> if (moves && !justShown) moveTo(0.0, now) else { big = 0.0; movedAt = -1.0 }
        }
        stripShownBefore = stripShown()
        follow()
    }

    private var stripShownBefore = true

    /** The keyboard just came up: whatever the screen is, Mochi is simply there. */
    private var justShown = true

    private fun moveTo(where: Double, now: Double) {
        if (MochiView.isStill) {
            big = where
            return
        }
        moveFrom = big
        moveTo = where
        movedAt = now
    }

    /** Where it last landed, until it is back. In dp from the top left of the keyboard. */
    private var landing: Pair<Double, Double>? = null

    /** Where the keys come from as they form: where it landed, or where it sits. In dp from the top left of the keyboard. */
    fun keysFormFrom(): Pair<Double, Double> {
        drop?.let { return it.floorX to it.floorY }
        landing?.let { return it }
        val (x, y, unit) = seat()
        return x to y + unit * 1.5
    }

    private fun prepare() {
        if (!keyboard.isAttachedToWindow) return
        if (mochi == null) mochi = Actor().also(keyboard::addView)
    }

    /** The sound is made before it is needed, for the drop it will be. */
    private fun prepareThud() {
        val again = nextDrop(home).again
        if (abs(again - thudFor) < 0.02) return
        thudFor = again
        thread { Thud(again).let { made -> keyboard.post { if (thudFor == again) { thud?.close(); thud = made } else made.close() } } }
    }

    private var signShown = true

    /** The strip's mic shows its sign, or Mochi is in its place. Only a change, which the button animates. */
    private fun showsSign(shows: Boolean) {
        if (shows == signShown) return
        signShown = shows
        mic.showsSign(shows)
    }

    private fun dp(px: Float) = (px / look.px(1f)).toDouble()

    /** Its seat in the key area: the middle of its head and half its width, in dp from the top left of the keyboard. */
    private fun seat(): Triple<Double, Double, Double> {
        val keys = dp(grid.height.toFloat())
        return Triple(dp(keyboard.width / 2f), dp(grid.top.toFloat()) + keys * Design.Size.mochiAreaAt, Design.Size.mochiArea.toDouble())
    }

    /** In the strip's mic, with its head a little above the middle, so that it and its handle fit in the round button. */
    private fun strip(): Triple<Double, Double, Double> {
        val unit = Design.Size.mochiStrip.toDouble()
        return Triple(dp(mic.right.toFloat()) - Design.Size.stripMic / 2 - unit * 0.25, dp(mic.top + mic.height / 2f) - unit * 0.95, unit)
    }

    private val floorY get() = dp(grid.top.toFloat()) + dp(grid.height.toFloat()) * Design.Size.mochiFloorAt

    /** In dp, from the top left of the keyboard: off its seat onto the floor, or out of the mic onto the lowest row. */
    private fun nextDrop(from: Home): MochiDrop {
        if (from == Home.SEAT) {
            val (x, y, unit) = seat()
            return MochiDrop(x, y, x + Design.Size.mochiRoll, floorY - Design.Size.mochiOnFloor * unit / Design.Size.mochiDrop, firstLean = UPRIGHT)
        }
        val row = grid.height / Design.Size.keyRows
        return MochiDrop(dp(mic.right.toFloat()) - Design.Size.stripMic / 2, dp(mic.top + mic.height / 2f) - 1.5, dp(keyboard.width * 0.6f), dp(grid.bottom - row / 2) + 4, firstLean = UPRIGHT)
    }

    private fun startDrop() {
        val mochi = mochi
        if (MochiView.isStill || mochi?.isDrawn != true || movedAt >= 0) return
        val from = home
        if (from == Home.NONE) return
        val drop = nextDrop(from)
        this.drop = drop
        droppedFrom = from
        landed = 0
        droppedAt = MochiView.now()
        if (from != Home.SEAT) {
            showsSign(false)
            grid.shake(drop, droppedAt)
        }
        floor.drop = if (from == Home.SEAT) drop else null
        floor.droppedAt = droppedAt
    }

    private fun stopDrop() {
        drop = null
        floor.drop = null
    }

    private fun wake() {
        isPosed = false
        if (isMoving || mochi == null) return
        isMoving = true
        Choreographer.getInstance().postFrameCallback(this)
    }

    private fun goAway() {
        isMoving = false
        Choreographer.getInstance().removeFrameCallback(this)
        mochi?.let(keyboard::removeView)
        mochi = null
        showsSign(true)
        drop = null
        floor.drop = null
        floor.isDrawn = false
        wasListening = false
        movedAt = -1.0
    }

    /** The keyboard's view goes. */
    fun close() {
        goAway()
        thud?.close()
        thud = null
        thudFor = -1.0
    }

    override fun doFrame(nanos: Long) {
        if (!isMoving) return
        justShown = false
        val now = MochiView.now()
        val dt = (now - last).coerceIn(0.0, 0.05)
        last = now
        motion.step(state.voice.toDouble(), now)
        mic.waveMoved()
        val mochi = mochi ?: return stop()
        val keepsMoving = drop?.let { fall(mochi, it, now) } ?: live(mochi, now, dt)
        floor.isDrawn = mochi.isDrawn
        bigMic()?.invalidate()
        if (keepsMoving) Choreographer.getInstance().postFrameCallback(this) else stop()
    }

    private fun stop() {
        isMoving = false
    }

    /** The drop: false once there is nothing more to see. */
    private fun fall(mochi: Actor, drop: MochiDrop, now: Double): Boolean {
        val since = now - droppedAt
        while (landed < drop.hits.size && drop.hits[landed].time <= since) {
            if (landed == 0) thud?.play() // the bounce is in that sound
            feedback.thud(isFirst = landed == 0)
            landed++
        }
        val out = ((since - drop.end - STAYS_LYING) / FADES).coerceIn(0.0, 1.0)
        if (out >= 1) {
            this.drop = null
            floor.drop = null
            floor.seen = 0.0
            landing = drop.floorX to drop.floorY
            awake = 0.0
            // It comes back where it lives now: on its seat, or small in the strip.
            if (home == Home.SEAT) { big = 1.0; seatedAt = now } else { big = 0.0; poppedAt = now }
            hide(mochi)
            return true
        }
        val at = drop.at(since)
        val onSeat = droppedFrom == Home.SEAT
        val unit = if (onSeat) Design.Size.mochiArea * (1 - 0.25 * out) else {
            // It comes out of the mic's sign, which is smaller
            val grown = 1 - (1 - min(1.0, since / 0.16)).pow(3)
            Design.Size.mochiDrop * (0.55 + 0.57 * grown) * (1 - 0.25 * out)
        }
        val lying = ((UPRIGHT - at.lean) / (UPRIGHT - LYING)).coerceIn(0.0, 1.0)
        floor.x = at.x + unit * 0.9 * lying
        floor.high = max(0.0, drop.floorY - at.y)
        floor.lying = lying
        floor.seen = if (onSeat) min(1.0, since / 0.05) * (1 - out) else 0.0
        mochi.pose(
            MochiLook(
                time = since.toFloat(),
                lean = at.lean.toFloat(),
                awake = max(0.0, 1 - since / 0.12).toFloat(),
                phase = motion.phase.toFloat(),
                gone = max(since, 0.001).toFloat(), // it closes its eyes happily
                opacity = (min(1.0, since / 0.05) * (1 - out)).toFloat(),
                squash = at.squash.toFloat(),
            ),
            look.px(at.x.toFloat()), look.px(at.y.toFloat()), look.px(unit.toFloat()), motion::level,
        )
        return true
    }

    /** Where it lives: false once it is still and the picture is up. */
    private fun live(mochi: Actor, now: Double, dt: Double): Boolean {
        val status = state.status.value
        val home = home
        // While it writes it has dropped and gone, and before it is drawn the mic is there: it comes back once that's done.
        if (home == Home.NONE || status.mic == Mic.Processing) {
            seatedAt = now
            poppedAt = now
            floor.seen = 0.0
            if (!isPosed) hide(mochi)
            if (opensOnMic && home == Home.STRIP) showsSign(false)
            return status.isBusy // the wave in the strip moves with it
        }
        showsSign(home != Home.STRIP || !mochi.isDrawn)
        landing = null // it is back
        // On its way between the strip and its seat.
        val moving = movedAt >= 0
        if (moving) {
            val k = min(1.0, (now - movedAt) / (Design.Time.mochiGrow / 1000.0))
            val eased = if (k < 0.5) 4 * k * k * k else 1 - (-2 * k + 2).pow(3) / 2
            big = moveFrom + (moveTo - moveFrom) * eased
            if (k >= 1) movedAt = -1.0
        }
        val (stripX, stripY, stripUnit) = strip()
        val (seatX, seatY, seatUnit) = seat()
        val e = big
        val x = stripX + (seatX - stripX) * e
        var y = stripY + (seatY - stripY) * e
        var unit = stripUnit + (seatUnit - stripUnit) * e
        if (moving) {
            y -= sin(PI * e) * 22 // an arc
            unit *= 1 + 0.08 * sin(PI * e) // and a little swell on the way
        }
        val still = MochiView.isStill
        var opacity = 1.0
        var fall = 0.0
        val seated = home == Home.SEAT && !moving && big > 0.999
        val inStrip = home == Home.STRIP && !moving && big < 0.001
        if (seated && !still) {
            // It comes in from above, asleep, with two small bounces.
            val since = now - seatedAt
            fall = if (since < 0.12) -40 * (1 - (since / 0.12).pow(2)) else -9 * exp(-7 * (since - 0.12)) * abs(sin((since - 0.12) * 11))
            opacity = min(1.0, since / 0.08)
        } else if (inStrip && !still) {
            // Back in the strip after a drop: it pops in.
            val since = now - poppedAt
            val k = min(1.0, since / 0.28)
            unit *= 0.6 + 0.4 * (1 + 2.2 * (k - 1).pow(3) + 1.2 * (k - 1).pow(2))
            opacity = min(1.0, since / 0.12)
        }
        // Waiting on its seat, it peeks now and then: its eyes half open, a look up at the box, and back to sleep.
        val since = now - seatedAt
        val every = Design.Time.mochiPeek / 1000.0
        val p = (since - 2) % every
        val peek = if (seated && !still && status.mic == Mic.Idle && !status.isStarting && since > 2 && p < 1.3) sin(PI * min(1.0, p / 1.3)).pow(0.6) else 0.0
        val listens = status.mic is Mic.Recording
        val wanted = if (listens) 1.0 else 0.55 * peek
        awake = if (still) wanted else awake + (wanted - awake) * (1 - exp(-dt * 9))
        val pressed = bigMic()?.isPressed == true
        squash += ((if (pressed) 0.9 else 1.0) - squash) * (1 - exp(-dt * 30))
        val level = motion.level(0.0)
        val time = if (still) 0.0 else now
        val drawn = mochi.pose(
            MochiLook(
                time = time.toFloat(),
                lean = (UPRIGHT + (0.05 * sin(time * 1.3) * (1 - awake) + 0.08 * level * sin(motion.phase)).takeIf { !still }.let { it ?: 0.0 }).toFloat(),
                awake = awake.toFloat(),
                eyesX = (-0.3 * peek).toFloat(),
                eyesY = (0.8 * peek).toFloat(),
                phase = motion.phase.toFloat(),
                opacity = opacity.toFloat(),
                squash = squash.toFloat(),
            ),
            look.px(x.toFloat()), look.px((y + fall).toFloat()), look.px(unit.toFloat()), motion::level,
        )
        // Its shadow on the floor, once it is near its seat; it stands on the end of its handle.
        floor.x = x + unit * 0.45
        floor.high = max(0.0, -fall) + (1 - e) * 120
        floor.lying = 0.0
        floor.seen = opacity * max(0.0, e * 2 - 1)
        floor.listens = if (still) (if (listens) 1.0 else 0.0) else floor.listens + ((if (listens) 1.0 else 0.0) - floor.listens) * 0.12
        if (drawn) isPosed = true
        // Asleep in the strip, still: one picture is enough. Everything else moves.
        val settled = inStrip && !listens && !status.isStarting && now - poppedAt > 0.3 && abs(squash - 1) < 0.001
        return !(still || settled) || !isPosed
    }

    /** Nothing of it to see, but drawn, so the chip is ready for the next time. */
    private fun hide(mochi: Actor) {
        if (mochi.pose(MochiLook(opacity = 0f), mochi.width / 2f, mochi.height / 2f, look.px(Design.Size.mochiDrop), motion::level)) isPosed = true
    }

    private companion object {
        /** In seconds. */
        const val STAYS_LYING = 0.35
        const val FADES = 0.28

        /** How it leans as it starts to drop, and lying down, as MochiDrop has it. */
        const val UPRIGHT = 0.42
        const val LYING = -0.783
    }
}
