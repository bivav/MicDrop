package com.bivav.micdrop.mochi

import com.bivav.micdrop.core.generated.Design
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class MovesTest {
    @Test fun aFallEndsOnTheFloorAndStaysThere() {
        for (floor in listOf(0.0, 1.0, 2.05, Fall.DEEPEST)) {
            val fall = Fall(floor)
            assertEquals(0.0, fall.at(0.0).y, 1e-9)
            val end = fall.at(fall.end)
            assertEquals(-floor, end.y, 1e-6)
            assertEquals(Fall.LYING, end.lean, 1e-6)
            assertEquals(1.0, end.squash, 1e-3)
        }
    }

    @Test fun aFallHopsFirstAndNeverGoesThroughTheFloor() {
        val fall = Fall(2.05)
        val moments = (0..2000).map { fall.at(fall.end * it / 2000) }
        assertTrue(moments.maxOf { it.y } > 0.05, "no hop")
        assertTrue(moments.minOf { it.y } >= -2.05 - 1e-6)
        assertTrue(moments.zipWithNext().all { (a, b) -> abs(a.y - b.y) < 0.05 }, "it jumps")
        assertTrue(fall.at(fall.landing + 0.012).squash < 0.9, "it isn't flat when it lands")
    }

    /** Out of the mic onto the lowest row, with bounces that lose their strength. */
    @Test fun theDropLandsOnTheKeysAndLiesStill() {
        val drop = MochiDrop(fromX = 360.0, fromY = 22.0, floorX = 236.0, floorY = 250.0)
        assertTrue(drop.hits.size in 2..4)
        assertTrue(drop.hits.zipWithNext().all { (a, b) -> a.power > b.power && a.time < b.time })
        assertTrue(drop.hits.all { abs(drop.at(it.time).y - 250.0) < 0.5 })
        val moments = (0..2000).map { drop.at(drop.end * it / 2000) }
        assertTrue(moments.maxOf { it.y } <= 250.0 + 1e-6)
        assertTrue(moments.zipWithNext().all { (a, b) -> a.x >= b.x - 1e-9 }, "it goes back")
        val end = drop.at(drop.end + 1)
        assertEquals(236.0, end.x, 1e-6)
        assertEquals(250.0, end.y, 1e-6)
        assertEquals(drop.hits[1].time - drop.hits[0].time, drop.again)
    }

    /** Nothing of it is there at first, and it sits before anybody has said a word. */
    @Test fun itComesIntoTheMicFromAbove() {
        val size = Design.Size.mochiSeat.toDouble()
        val x = MochiSeat.x(buttonRight = 387.0)
        val y = MochiSeat.y(buttonMiddle = 22.5)
        assertTrue(x + size < 387 && x - size > 387 - Design.Size.micListening, "it isn't in the button")
        val path = MochiSeat.fall(x, y)
        assertTrue(path.at(0.0).y + 2.7 * size < 0, "it is seen at once")
        assertTrue(path.end < 0.5)
        assertTrue((0..60).all { path.at(it / 60.0).y <= y + 0.01 }, "it goes through its seat")
        val end = path.at(path.end + 1)
        assertEquals(x, end.x, 1e-6)
        assertEquals(y, end.y, 1e-6)
        assertEquals(MochiSeat.LEAN, end.lean, 1e-6)
    }

    @Test fun theDropBeginsAsItSat() {
        val drop = MochiDrop(fromX = 354.0, fromY = 16.0, floorX = 236.0, floorY = 250.0)
        assertEquals(MochiSeat.LEAN, drop.at(0.0).lean, 1e-6)
        assertEquals(Fall.LYING, drop.at(drop.end + 1).lean, 1e-6)
    }

    @Test fun theWaveGoesUpQuicklyDownGentlyAndNeverJumps() {
        val wave = WaveMotion()
        var time = 0.0
        fun run(level: Double, seconds: Double): List<Double> = (0 until (seconds * 60).toInt()).map {
            time += 1.0 / 60
            wave.step(level, time)
            wave.level(0.0)
        }
        val up = run(1.0, 0.25)
        assertTrue(up.last() > 0.9)
        assertTrue(up.zipWithNext().all { (a, b) -> b - a in 0.0..0.2 })
        assertTrue(run(0.0, 0.1).last() > 0.4, "it falls down at once")
        assertTrue(run(0.0, 1.0).last() < 0.01)
        // What it was a moment ago is remembered.
        run(1.0, 0.5)
        run(0.0, 0.5)
        assertTrue(wave.level(0.5) > 0.8)
        assertTrue(wave.level(0.0) < 0.2)
    }

    /** Short, quiet enough not to be cut off, and it ends in silence. */
    @Test fun theThudHasASecondKnock() {
        val sound = Thud.wave(again = 0.4)
        assertEquals(((0.4 + 0.3) * Thud.RATE).toInt(), sound.size)
        fun loud(from: Double, long: Double) = (0 until (long * Thud.RATE).toInt()).maxOf { abs(sound[(from * Thud.RATE).toInt() + it].toInt()) }
        assertTrue(loud(0.0, 0.1) in 8_000..32_000)
        assertTrue(loud(0.4, 0.05) > 3 * loud(0.35, 0.04))
        assertTrue(abs(sound.last().toInt()) < 100)
    }
}
