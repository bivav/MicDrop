package com.bivav.micdrop.core

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.random.Random

/** Sounds made with numbers, for the ear: about as loud as in a room, -1 to 1. Every one is the same each time. */
internal object MadeSounds {
    private const val RATE = LiveSession.RATE
    private const val LOUD = 0.15

    fun silence(seconds: Double) = DoubleArray((seconds * RATE).toInt())

    private fun make(seconds: Double, sound: (time: Double) -> Double) = DoubleArray((seconds * RATE).toInt()) { sound(it / RATE.toDouble()) }

    /** Soft at both ends. */
    private fun edge(time: Double, seconds: Double, of: Double) = min(1.0, min(time, seconds - time) / of)

    /**
     * Somebody whistles from [from] to [to] Hz. Nobody holds a note quite still: it goes up and down by some [cents] (hundredths of a
     * semitone), a little irregularly, with a breath beside it.
     */
    fun whistle(seconds: Double, from: Double = 1500.0, to: Double = from, cents: Double = 20.0, seed: Int = 1): DoubleArray {
        val random = Random(seed)
        var turn = 0.0
        return make(seconds) { time ->
            val wobble = cents * (0.7 * sin(2 * PI * 4.3 * time + seed) + 0.5 * sin(2 * PI * 1.7 * time + 2 * seed))
            turn += from * (to / from).pow(time / seconds) * 2.0.pow(wobble / 1200) / RATE
            LOUD * edge(time, seconds, 0.05) * (sin(2 * PI * turn) + 0.04 * sin(4 * PI * turn) + 0.05 * random.nextDouble(-1.0, 1.0))
        }
    }

    /** A phone: the same tones all the time, exactly. */
    fun beep(seconds: Double, vararg hertz: Double) =
        make(seconds) { time -> LOUD * edge(time, seconds, 0.005) * hertz.sumOf { sin(2 * PI * it * time) } / hertz.size }

    /** Struck, and fading away. Two that are almost the same make it swing. */
    fun bell(seconds: Double, hertz: Double) =
        make(seconds) { time -> LOUD * exp(-time * 7) * (sin(2 * PI * hertz * time) + 0.3 * sin(2 * PI * hertz * 1.004 * time)) }

    /** As alive as a whistle, and fading like a bell. */
    fun vibraphone(seconds: Double, hertz: Double) = whistle(seconds, hertz).mapIndexed { i, it -> it * exp(-i * 5.0 / RATE) }.toDoubleArray()

    /** As alive as a whistle, and with all that goes with a string. */
    fun violin(seconds: Double, hertz: Double): DoubleArray {
        val parts = (1..6).map { whistle(seconds, hertz * it) }
        return DoubleArray(parts[0].size) { i -> parts.withIndex().sumOf { (n, part) -> part[i] / (n + 1) } / 2 }
    }

    /** A fridge: 50 times a second, and all that goes with it. */
    fun hum(seconds: Double) = make(seconds) { time -> LOUD * (1..8).sumOf { sin(2 * PI * 100 * it * time + it) / it } / 2 }

    /** From deep to high as loud as each other, or deeper: water, or wind. */
    fun hiss(seconds: Double, isDeep: Boolean = false): DoubleArray {
        val random = Random(3)
        var last = 0.0
        return make(seconds) {
            val new = random.nextDouble(-1.0, 1.0)
            last = if (isDeep) 0.97 * last + 0.2 * new else new
            LOUD * last
        }
    }

    /** A fan turns: its rush goes up and down twenty times a second, over a hum that is always the same. */
    fun fan(seconds: Double): DoubleArray {
        val rush = hiss(seconds, isDeep = true)
        return DoubleArray(rush.size) { val time = it / RATE.toDouble(); rush[it] * (1 + 0.4 * sin(2 * PI * 20 * time)) + 0.1 * LOUD * sin(2 * PI * 140 * time) }
    }

    /** Or keys that are typed on: [every] so many seconds. */
    fun claps(seconds: Double, every: Double = 0.4): DoubleArray {
        val random = Random(5)
        return make(seconds) { time -> 2 * LOUD * exp(-(time % every) * 90) * random.nextDouble(-1.0, 1.0) }
    }

    /** A tune on something like a flute or an organ: each note exactly what it is. */
    fun tune(seconds: Double, harmonics: Int, base: Double = 220.0): DoubleArray {
        val steps = listOf(0, 4, 7, 12, 7, 5, 2, 0)
        return make(seconds) { time ->
            val note = base * 2.0.pow(steps[(time / 0.3).toInt() % steps.size] / 12.0)
            LOUD * edge(time % 0.3, 0.3, 0.02) * (1..harmonics).sumOf { sin(2 * PI * note * it * time) / it }
        }
    }

    /**
     * Somebody talks, [pitch] deep or high: the throat makes a tone with many harmonics that never keeps still, the mouth makes some
     * of them louder, and there is an s or a gap between the syllables.
     */
    fun voice(seconds: Double, pitch: Double = 120.0): DoubleArray {
        val random = Random(7)
        val syllable = 0.22
        val mouths = listOf(listOf(700.0, 1200.0), listOf(300.0, 2200.0), listOf(500.0, 900.0), listOf(400.0, 1900.0))
        var turn = 0.0
        return make(seconds) { time ->
            val number = (time / syllable).toInt()
            val within = time % syllable
            turn += pitch * (1 + 0.12 * sin(2 * PI * 0.9 * time) + 0.05 * sin(2 * PI * 2.3 * time + 1) - 0.1 * within) / RATE
            if (within > 0.16) {
                if (number % 3 == 0) 0.15 * LOUD * random.nextDouble(-1.0, 1.0) else 0.0
            } else {
                val mouth = mouths[number % mouths.size]
                val sound = (1..(3500 / pitch).toInt()).sumOf { harmonic ->
                    val hertz = harmonic * pitch
                    sin(2 * PI * harmonic * turn) * (0.1 + mouth.maxOf { exp(-abs(hertz - it) / 150) }) / harmonic.toDouble().pow(0.3)
                }
                LOUD * 0.5 * edge(within, 0.16, 0.03) * sound
            }
        }
    }

    /** One after the other, in a room that is never quite silent. */
    fun room(vararg sounds: DoubleArray): DoubleArray {
        val random = Random(11)
        return sounds.reduce { all, next -> all + next }.also { for (i in it.indices) it[i] += 0.002 * random.nextDouble(-1.0, 1.0) }
    }

    /** As the microphone gives it. */
    fun bytes(sound: DoubleArray): ByteArray = ByteBuffer.allocate(2 * sound.size).order(ByteOrder.LITTLE_ENDIAN).apply {
        for (sample in sound) putShort((max(-1.0, min(1.0, sample)) * 32_767).toInt().toShort())
    }.array()
}
