package com.bivav.micdrop.core

import com.bivav.micdrop.core.MadeSounds.beep
import com.bivav.micdrop.core.MadeSounds.bell
import com.bivav.micdrop.core.MadeSounds.claps
import com.bivav.micdrop.core.MadeSounds.fan
import com.bivav.micdrop.core.MadeSounds.hiss
import com.bivav.micdrop.core.MadeSounds.hum
import com.bivav.micdrop.core.MadeSounds.room
import com.bivav.micdrop.core.MadeSounds.silence
import com.bivav.micdrop.core.MadeSounds.tune
import com.bivav.micdrop.core.MadeSounds.vibraphone
import com.bivav.micdrop.core.MadeSounds.violin
import com.bivav.micdrop.core.MadeSounds.voice
import com.bivav.micdrop.core.MadeSounds.whistle
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** What a voice is and what a whistle, in sounds that are made here. The sound is heard as it comes, a tenth of a second at a time. */
class SoundEarTest {
    private class Found(val voices: List<Double>, val pauses: List<Double>, val whistles: List<Double>)

    private fun heard(sound: DoubleArray, piece: Int = 4800): List<Heard> {
        val ear = SoundEar()
        return MadeSounds.bytes(sound).toList().chunked(piece).flatMap { ear.hear(it.toByteArray()) }
    }

    private fun find(vararg sounds: DoubleArray): Found {
        val pauses = PauseFinder()
        val whistles = WhistleFinder()
        val moments = heard(room(*sounds)).map { Triple(it.at, pauses.hear(it), whistles.hear(it)) }
        return Found(
            moments.filter { it.second == PauseFinder.Moment.VOICE }.map { it.first },
            moments.filter { it.second == PauseFinder.Moment.PAUSE }.map { it.first },
            moments.filter { it.third }.map { it.first },
        )
    }

    @Test fun itAnswersTenTimesASecond() {
        val sound = room(silence(0.5), voice(1.0))
        val answers = heard(sound)
        assertEquals((1..15).map { it / 10.0 }, answers.map { it.at })
        assertEquals(answers, heard(sound, piece = 777), "However the sound comes, also with half a sample")
        assertTrue(answers[3].level < -40 && answers.last().level > -30, "It tells how loud it is: $answers")
        assertTrue(heard(silence(1.0)).all { it.speech == 0.0 && it.whistle == 0.0 }, "A microphone that hears nothing at all")
    }

    // A voice

    @Test fun aVoiceIsHeardAndSoIsItsEnd() {
        for (pitch in listOf(85.0, 120.0, 180.0, 230.0, 300.0)) {
            val found = find(silence(1.0), voice(2.0, pitch), silence(2.0), voice(1.5, pitch), silence(2.0))
            assertEquals(2, found.voices.size, "$pitch Hz")
            assertEquals(2, found.pauses.size, "$pitch Hz")
            assertTrue(found.voices[0] in 1.0..1.8, "$pitch Hz: noticed at ${found.voices[0]}")
            assertTrue(abs(found.pauses[0] - 4.0) < 0.35, "$pitch Hz: a second after its end, at ${found.pauses[0]}")
            assertTrue(found.whistles.isEmpty(), "$pitch Hz")
        }
    }

    @Test fun whatIsNotAVoice() {
        val sounds = mapOf(
            "a hum" to hum(4.0), "a fan" to fan(4.0), "water" to hiss(4.0), "wind" to hiss(4.0, isDeep = true), "claps" to claps(4.0), "keys" to claps(4.0, every = 0.13),
            "a beep" to beep(2.0, 1000.0), "a deep beep" to beep(2.0, 220.0), "a ringing phone" to beep(2.0, 440.0, 480.0), "an organ" to tune(5.0, harmonics = 8),
            "a flute" to tune(5.0, harmonics = 2, base = 440.0), "a whistle" to whistle(2.0),
        )
        for ((name, sound) in sounds) assertEquals(emptyList(), find(silence(1.0), sound, silence(1.0)).voices, name)
    }

    /** It goes on all the time, and the voice still has an end. */
    @Test fun aVoiceBesideAFan() {
        val all = fan(7.0)
        val voice = silence(2.0) + voice(2.0) + silence(3.0)
        val found = find(DoubleArray(all.size) { all[it] * 0.1 + voice[it] })
        assertEquals(1, found.voices.size)
        assertEquals(1, found.pauses.size)
    }

    // A whistle

    @Test fun aWhistleIsNoticedOnce() {
        for (hertz in listOf(700.0, 1100.0, 1500.0, 2200.0, 3200.0)) for (seconds in listOf(0.45, 0.8, 2.0)) {
            val found = find(silence(1.0), whistle(seconds, hertz), silence(1.0))
            assertEquals(1, found.whistles.size, "$hertz Hz for $seconds s")
            assertTrue(found.whistles[0] in 1.3..1.7, "$hertz Hz for $seconds s: at ${found.whistles[0]}")
        }
    }

    @Test fun itMayGoUpOrDown() {
        for ((from, to) in listOf(1000.0 to 2000.0, 2400.0 to 1200.0, 900.0 to 1300.0)) {
            assertEquals(1, find(silence(1.0), whistle(0.5, from, to), silence(1.0)).whistles.size, "$from to $to")
        }
        // As after somebody on the street
        assertEquals(1, find(silence(1.0), whistle(0.4, 1000.0, 2400.0), silence(0.1), whistle(0.6, 1800.0, 900.0), silence(1.0)).whistles.size)
    }

    @Test fun aTuneIsOneAndTwoAreTwo() {
        val tune = listOf(1400.0, 1600.0, 1750.0, 1400.0, 1900.0).flatMapIndexed { i, hertz -> listOf(whistle(0.35, hertz, seed = i), silence(0.1)) }
        assertEquals(1, find(silence(1.0), *tune.toTypedArray(), silence(1.0)).whistles.size)
        val apart = (1..6).flatMap { listOf(whistle(0.5, seed = it), silence(0.7)) }
        assertEquals(6, find(silence(1.0), *apart.toTypedArray()).whistles.size)
    }

    /** One that isn't a whistle sends what nobody wanted to send. */
    @Test fun whatIsNotAWhistle() {
        val sounds = mapOf(
            "a beep" to beep(1.0, 1000.0), "a high beep" to beep(0.4, 2000.0), "two tones, as of keys on a phone" to beep(0.5, 852.0, 1336.0),
            "three beeps" to beep(0.3, 1800.0) + silence(0.1) + beep(0.3, 1800.0) + silence(0.1) + beep(0.3, 1800.0),
            "a bell" to bell(1.5, 1200.0), "a soft bell" to bell(1.5, 2400.0), "a tune of a phone" to tune(3.0, harmonics = 1, base = 880.0),
            "an organ" to tune(3.0, harmonics = 8), "a vibraphone" to vibraphone(1.5, 1400.0), "a violin" to violin(2.0, 900.0), "water" to hiss(2.0), "wind" to hiss(2.0, isDeep = true), "a fan" to fan(2.0), "a hum" to hum(2.0),
            "claps" to claps(2.0), "a voice" to voice(3.0), "a high voice" to voice(3.0, pitch = 300.0),
            "a whistle too short to be one" to whistle(0.2), "somebody else's tone, too deep to be one" to whistle(1.0, 400.0),
        )
        for ((name, sound) in sounds) assertEquals(emptyList(), find(silence(1.0), sound, silence(1.0)).whistles, name)
    }

    /** As soft as the room: then it is far away, and not for this phone. */
    @Test fun aWhistleFarAwayIsNone() {
        val far = whistle(1.0).map { it * 0.005 }.toDoubleArray()
        assertEquals(emptyList(), find(silence(1.0), far, silence(1.0)).whistles)
    }
}
