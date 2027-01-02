package com.bivav.micdrop.mochi

import com.bivav.micdrop.core.generated.Design
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

// How Mochi moves, the same as on the Mac and the iPhone (Mochi.swift, Wave.swift, MochiView.swift).
// Times are in seconds.

private fun square(x: Double) = x * x

/** One moment of a fall: where it is, how it leans and how flat it is. */
class Moment(val x: Double, val y: Double, val lean: Double, val squash: Double)

/** On the stage: a small hop, down to the floor, two bounces, and then it lies there. Lengths in sizes of Mochi, y goes up. */
class Fall(floor: Double = DEEPEST) {
    private val floor = floor.coerceIn(0.0, DEEPEST)
    private val hit = sqrt(HOP * HOP + 2 * PULL * this.floor)
    val landing = (HOP + hit) / PULL
    val bounce = 2 * 0.36 * hit / PULL
    private val small = 2 * 0.36 * 0.34 * hit / PULL
    val end = landing + 0.88

    fun at(t: Double): Moment {
        fun flat(time: Double, much: Double, long: Double) = much * min(1.0, hit / 17) * exp(-square((t - time - 0.012) / long))
        fun high(t: Double, long: Double) = PULL / 2 * t * (long - t)
        val squash = 1 - flat(landing, 0.24, 0.040) - flat(landing + bounce, 0.10, 0.035)
        val x = 0.25 * min(1.0, t / landing)
        val a = t - landing
        val b = a - bounce
        return when {
            t < landing -> {
                val e = t / landing
                Moment(x, HOP * t - PULL / 2 * t * t, LYING * (0.25 * e + 0.75 * e * e), squash)
            }
            a < bounce -> Moment(x, high(a, bounce) - floor, LYING - 0.30 * sin(PI * a / bounce), squash)
            b < small -> Moment(x, high(b, small) - floor, LYING - 0.08 * sin(PI * b / small), squash)
            else -> Moment(x, -floor, LYING, squash)
        }
    }

    companion object {
        const val DEEPEST = 3.45
        const val LYING = -0.783
        private const val PULL = 42.0
        private const val HOP = 2.6
    }
}

/** Where Mochi sits while it listens: in the place of the mic, as high as its button. In dp. */
object MochiSeat {
    const val LEAN = -0.25

    /** The middle of its head: its handle goes down to the right, as far as the button is round there. */
    fun x(buttonRight: Double) = buttonRight - Design.Size.stripMic / 2 - 1.2 * Design.Size.mochiSeat
    fun y(buttonMiddle: Double) = buttonMiddle - 0.66 * Design.Size.mochiSeat

    /** Into its button, without a hop. All of it is above the keyboard at first, where nothing of it is seen. */
    fun fall(x: Double, y: Double) = MochiDrop(x, -3.0 * Design.Size.mochiSeat, x, y, hop = 0.0, firstLean = 0.2, lastLean = LEAN)
}

/**
 * On the keyboard: out of the mic, down onto the lowest row of keys, and bounces that lose their strength. It also comes into the
 * mic that way. In dp, y goes down.
 */
class MochiDrop(
    private val fromX: Double, private val fromY: Double, val floorX: Double, val floorY: Double,
    private val hop: Double = 150.0, private val firstLean: Double = MochiSeat.LEAN, private val lastLean: Double = Fall.LYING,
) {
    class Hit(val time: Double, val x: Double, val y: Double, val power: Double)

    val hits: List<Hit>

    /** It lies still. */
    val end: Double

    init {
        var speed = sqrt(hop * hop + 2 * PULL * max(0.0, floorY - fromY))
        val times = mutableListOf((hop + speed) / PULL)
        while (speed * SPRINGY > 60) {
            speed *= SPRINGY
            times += times.last() + 2 * speed / PULL
        }
        end = times.last()
        hits = times.mapIndexed { i, time -> Hit(time, across(time), floorY, SPRINGY.pow(i)) }
    }

    /**
     * How much the key with its middle at [x], [y] gives way where it lands, in dp down, and how much of the ring of light
     * that runs out from there is on it, 0 to 1. [since]: seconds since it dropped.
     */
    fun givesWay(x: Double, y: Double, since: Double): Pair<Double, Double> {
        var down = 0.0
        var lit = 0.0
        for (hit in hits) {
            val far = sqrt(square(x - hit.x) + square((y - hit.y) * 1.15))
            val after = since - hit.time
            val felt = after - far / 900
            if (felt > 0) down += 8.5 * hit.power * exp(-far / 175 - 7.5 * felt) * sin(2 * PI * felt / 0.27)
            if (after > 0) lit += 0.85 * hit.power * exp(-square((after * 620 - far) / 44) - far / 230)
        }
        return down to min(lit, 1.0)
    }

    /** From the first landing to the second. */
    val again: Double get() = if (hits.size > 1) hits[1].time - hits[0].time else 0.0

    private fun across(t: Double) = fromX + (floorX - fromX) * (1 - (1 - min(1.0, t / end)).pow(1.25))

    fun at(t: Double): Moment {
        val squash = 1 - hits.sumOf { 0.24 * it.power * exp(-square((t - it.time - 0.012) / 0.04)) }
        val first = hits[0].time
        if (t < first) {
            val part = t / first
            return Moment(across(t), fromY - hop * t + PULL / 2 * t * t, firstLean + (lastLean - firstLean) * part * part, squash)
        }
        val i = hits.indexOfLast { it.time <= t }
        if (i + 1 >= hits.size) return Moment(floorX, floorY, lastLean, squash)
        val since = t - hits[i].time
        val long = hits[i + 1].time - hits[i].time
        return Moment(across(t), floorY - PULL / 2 * since * (long - since), lastLean - 0.9 * long * sin(PI * since / long), squash)
    }

    private companion object {
        const val PULL = 2500.0
        const val SPRINGY = 0.4
    }
}

/** Turns the levels of the microphone into one flowing movement: up quickly, down gently, never a jump. */
class WaveMotion {
    private class Past(val time: Double, val level: Double)

    var phase = 0.0
        private set
    private var near = 0.0
    private var now = 0.0
    private var last: Double? = null
    private val past = ArrayDeque<Past>()

    fun step(level: Double, time: Double) {
        val dt = (time - (last ?: time)).coerceIn(0.0, 0.05)
        last = time
        near += (level - near) * (1 - exp(-dt * if (level > near) 22 else 7))
        now += (near - now) * (1 - exp(-dt * 20)) // the second time rounds off the corners
        phase += dt * (0.9 + 4.6 * now)
        past += Past(time, now)
        while (past.size > 1 && past[1].time <= time - MEMORY - 0.1) past.removeFirst()
    }

    /** How loud it was so many seconds [ago]. */
    fun level(ago: Double): Double {
        val time = (last ?: return now) - ago
        val after = past.indexOfFirst { it.time >= time }
        if (after < 0) return now
        if (after == 0) return past[0].level
        val a = past[after - 1]
        val b = past[after]
        return a.level + (b.level - a.level) * (time - a.time) / max(b.time - a.time, 1e-6)
    }

    companion object {
        /** How far back it remembers. */
        const val MEMORY = 0.9
    }
}
