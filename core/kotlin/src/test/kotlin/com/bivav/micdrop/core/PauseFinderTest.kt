package com.bivav.micdrop.core

import com.bivav.micdrop.core.PauseFinder.Moment
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Where a voice begins and ends, and what is a whistle, from the answers of an ear. The iPhone finds them in the same way. */
class PauseFinderTest {
    private class Part(val seconds: Double, val speech: Double, val level: Int)

    /** Ten answers a second, as [SoundEar] gives them: a part lasts so many seconds, sounds so much like speech, and is so loud. */
    private fun moments(vararg parts: Part, swing: Int = 3): List<Pair<Moment, Double>> {
        val finder = PauseFinder()
        val found = mutableListOf<Pair<Moment, Double>>()
        var tick = 0
        var end = 0.0
        for (part in parts) {
            end += part.seconds
            while (tick * 0.1 < end - 0.001) {
                val moment = finder.hear(Heard(part.speech, 0.0, (part.level + if (tick % 3 == 0) swing else -swing).toFloat(), tick * 0.1))
                if (moment != Moment.NOTHING) found += moment to tick * 0.1
                tick++
            }
        }
        return found
    }

    private val once = listOf(Moment.VOICE, Moment.PAUSE)

    @Test fun aPauseOfASecondEndsIt() {
        val found = moments(Part(1.0, 0.2, -45), Part(2.0, 0.8, -22), Part(2.0, 0.2, -45))
        assertEquals(once, found.map { it.first })
        assertTrue(abs(found[0].second - 1.1) < 0.11 && abs(found[1].second - 3.95) < 0.11, "$found")
    }

    @Test fun aBreathDoesNot() {
        assertEquals(once, moments(Part(1.0, 0.2, -45), Part(1.0, 0.8, -22), Part(0.5, 0.2, -45), Part(1.0, 0.8, -22), Part(2.0, 0.2, -45)).map { it.first })
    }

    @Test fun itGoesOnAfterwards() {
        assertEquals(once + once, moments(Part(1.0, 0.2, -45), Part(1.0, 0.8, -22), Part(2.0, 0.2, -45), Part(1.0, 0.8, -22), Part(2.0, 0.2, -45)).map { it.first })
    }

    /** In a room with an echo a voice is as steady as a fan, so how loud it is doesn't tell. */
    @Test fun aSteadyVoiceIsAVoice() {
        assertEquals(once, moments(Part(1.0, 0.2, -39), Part(3.0, 0.8, -21), Part(2.0, 0.2, -39), swing = 1).map { it.first })
    }

    /** What a microphone told in a real room: one sentence through a loudspeaker, over at 4.6 seconds. */
    @Test fun aRealRoom() {
        val levels = listOf(
            -46, -47, -46, -47, -47, -45, -47, -47, -48, -47, -47, -41, -29, -30, -41, -27, -26, -32, -30, -36, -29, -31, -29, -28, -35,
            -31, -40, -32, -32, -30, -32, -32, -32, -31, -34, -31, -29, -28, -32, -37, -46, -47, -47, -46, -47, -46, -47, -48, -47, -47,
            -46, -47, -46, -46, -46, -46, -47,
        )
        val speech = listOf(
            22, 26, 23, 18, 26, 14, 16, 13, 18, 25, 27, 27, 36, 55, 73, 83, 77, 83, 90, 80, 82, 90, 84, 81, 80, 77, 81, 74, 82, 73, 84,
            84, 77, 71, 64, 59, 84, 84, 75, 82, 70, 67, 60, 26, 31, 26, 20, 26, 29, 24, 17, 16, 29, 24, 30, 33, 30,
        )
        val finder = PauseFinder()
        val found = levels.indices.mapNotNull { i ->
            finder.hear(Heard(speech[i] / 100.0, 0.0, levels[i].toFloat(), (i + 6) * 0.1)).takeIf { it != Moment.NOTHING }?.let { "$it ${i + 6}" }
        }
        assertEquals(listOf("VOICE 20", "PAUSE 55"), found)
    }

    @Test fun otherSoundsAreNoVoice() {
        assertEquals(emptyList(), moments(Part(1.0, 0.2, -45), Part(5.0, 0.15, -20), Part(1.0, 0.2, -45))) // a fan, keys, music
        assertEquals(emptyList(), moments(Part(3.0, 0.2, -39), Part(0.1, 0.72, -39), Part(3.0, 0.2, -39), swing = 1)) // unsure for a moment
        // They don't keep a pause from being one
        assertEquals(once, moments(Part(1.0, 0.2, -45), Part(2.0, 0.8, -20), Part(2.0, 0.15, -30)).map { it.first })
    }

    /** It goes on when the user stops, but it is much softer. */
    @Test fun aTelevisionInTheBackIsNoReasonToWait() {
        val found = moments(Part(1.0, 0.2, -60), Part(2.0, 0.8, -18), Part(6.0, 0.9, -42))
        assertEquals(once, found.map { it.first })
        assertTrue(found.last().second < 4.3, "$found")
    }

    @Test fun talkingFromTheFirstMoment() {
        assertEquals(once, moments(Part(1.5, 0.8, -22), Part(2.0, 0.2, -45)).map { it.first })
    }

    @Test fun aLongSentenceIsNotCut() {
        val parts = List(30) { listOf(Part(0.9, 0.8, -22), Part(0.3, 0.5, -30), Part(0.4, 0.25, -44)) }.flatten()
        assertEquals(once, moments(Part(1.0, 0.2, -45), *parts.toTypedArray(), Part(2.0, 0.2, -45)).map { it.first })
    }

    @Test fun whatIsWrittenAlreadyDoesNotBeginAgain() {
        val finder = PauseFinder()
        val found = (0 until 60).map { tick ->
            if (tick == 20) finder.end()
            // half a second is heard at once
            finder.hear(Heard(if (tick < 24) 0.8 else 0.2, 0.0, if (tick >= 20) -50f else if (tick % 3 == 0) -20f else -30f, tick * 0.1))
        }
        assertEquals(listOf(Moment.VOICE), found.filter { it != Moment.NOTHING })
    }

    // Whistles

    private fun whistles(sure: List<Double>, loud: Float = -20f): Int {
        val finder = WhistleFinder()
        val quiet = List(10) { 0.01 }
        return (quiet + sure + quiet).withIndex().count { (tick, whistle) -> finder.hear(Heard(0.0, whistle, if (whistle > 0.3) loud else -45f, tick * 0.1)) }
    }

    @Test fun aWhistleIsNoticedOnce() {
        assertEquals(1, whistles(listOf(0.4, 0.95, 1.0, 1.0, 0.99, 0.5)))
        assertEquals(1, whistles(listOf(0.46, 0.88, 0.61, 0.89, 0.6))) // a short one
        assertEquals(1, whistles(listOf(0.9, 1.0, 1.0, 0.2, 0.1, 0.8, 1.0, 1.0, 0.4))) // a tune
        assertEquals(2, whistles(listOf(0.9, 1.0, 1.0) + List(12) { 0.05 } + listOf(0.8, 1.0, 1.0))) // one, and another one
    }

    /** What the iPhone's recogniser told about somebody who whistled eleven times, about a second apart. */
    @Test fun everyWhistleInARowCounts() {
        val told = listOf(
            4, 0, 0, 2, 3, 32, 99, 99, 99, 99, 99, 8, 5, 3, 2, 82, 99, 99, 99, 99, 97, 14, 14, 9, 88, 99, 99, 99, 99, 39, 8, 3, 2, 1, 1,
            51, 99, 99, 99, 96, 44, 5, 3, 1, 3, 87, 99, 99, 99, 97, 83, 39, 11, 4, 2, 38, 99, 99, 99, 99, 98, 13, 5, 3, 1, 31, 97, 99,
            99, 99, 42, 3, 3, 10, 79, 99, 99, 99, 82, 14, 4, 3, 2, 84, 99, 99, 99, 99, 52, 6, 3, 4, 84, 98, 99, 99, 91, 11, 2, 2, 3, 54,
            99, 99, 99, 99, 50, 22, 3, 2, 1, 3,
        )
        assertEquals(11, whistles(told.map { it / 100.0 }))
    }

    @Test fun whatOnlySoundsLikeOneIsNot() {
        assertEquals(0, whistles(listOf(0.6, 0.75, 0.78, 0.72, 0.6))) // a phone that rings
        assertEquals(0, whistles(listOf(0.2, 0.97, 0.3))) // sure only once
        assertEquals(0, whistles(listOf(0.95, 1.0, 1.0, 0.9), loud = -44f)) // as soft as the room
    }
}
