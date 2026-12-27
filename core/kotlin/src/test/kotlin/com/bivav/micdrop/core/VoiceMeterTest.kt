package com.bivav.micdrop.core

import kotlin.math.pow
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** The same numbers as the iPhone's `WaveTests`. */
class VoiceMeterTest {
    private class Strengths(val before: List<Float>, val words: List<Float>, val after: List<Float>)

    /** Ten levels a second, in dB: the room, words with short gaps between them, and the room again. */
    private fun strengths(room: Int, voice: Int, startsAtOnce: Boolean = false, zerosFirst: Int = 0): Strengths {
        val meter = VoiceMeter()
        repeat(zerosFirst) { assertEquals(0f, meter.strength(0f)) }
        fun say(levels: List<Int>) = levels.map { meter.strength(10f.pow(it / 20f)) }
        val quiet = List(20) { room + listOf(0, 2, -1, 1, 3, -2)[it % 6] }
        val words = List(40) { if (it % 5 == 4) room + 3 else voice + listOf(0, -4, 2, -7)[it % 4] }
        return Strengths(if (startsAtOnce) emptyList() else say(quiet), say(words), say(quiet + quiet))
    }

    private fun middle(all: List<Float>) = all.sorted()[all.size / 2]

    @Test fun itMovesForASoftVoiceAsForALoudOne() {
        for ((room, voice) in listOf(-68 to -48, -60 to -42, -50 to -30, -45 to -18)) {
            val words = strengths(room, voice).words
            assertTrue(middle(words) > 0.35f, "room $room, voice $voice: ${middle(words)}")
            assertTrue(words.max() > 0.6f, "room $room, voice $voice: ${words.max()}")
        }
    }

    /** Somebody speaks as soon as it listens, before there was any silence. */
    @Test fun itMovesWhenSomebodySpeaksAtOnce() {
        for ((room, voice) in listOf(-60 to -42, -45 to -18)) {
            assertTrue(middle(strengths(room, voice, startsAtOnce = true).words) > 0.35f, "room $room, voice $voice")
        }
    }

    @Test fun itRestsWhileNobodySpeaks() {
        for ((room, voice) in listOf(-80 to -40, -60 to -42, -50 to -30, -38 to -14)) {
            val all = strengths(room, voice)
            assertTrue(all.before.max() < 0.1f, "room $room")
            assertTrue(all.after.max() < 0.1f, "room $room")
        }
    }

    /** The first levels are 0, before the microphone gave anything. That isn't how quiet the room is. */
    @Test fun itRestsInANoisyRoomThatBeganWithNothing() {
        assertTrue(strengths(room = -38, voice = -14, zerosFirst = 2).before.max() < 0.1f)
    }
}
