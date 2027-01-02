package com.bivav.micdrop.core

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

/** What was heard, ten times a second. [at]: in seconds of sound since the first. */
public data class Heard(
    /** How sure it is, from 0 to 1, for the last half second. */
    val speech: Double = 0.0,
    val whistle: Double = 0.0,
    /** How loud the newest tenth of a second is, in dB. 0 is the loudest there is. */
    val level: Float = -160f,
    val at: Double = 0.0,
) {
    /** The same from 0 to 1, as a [VoiceMeter] takes it. */
    val loudness: Float get() = 10f.pow(level / 20)
}

/**
 * Tells a voice and a whistle from every other sound, by what they are made of. Android has nothing of its own for that. How loud
 * something is doesn't tell: a voice in a room with an echo is as steady as a fan.
 *
 * A voice has a pitch, as the throat opens and closes 70 to 400 times a second, with many harmonics above it, and it never keeps
 * quite still. A whistle is a single tone with next to nothing beside it, held for a moment, and never quite still either: that
 * tells it from a phone that beeps. Nothing leaves the phone, and no sound is kept.
 */
public class SoundEar {
    private val window = DoubleArray(WINDOW) { 0.5 - 0.5 * cos(2 * PI * (it + 0.5) / WINDOW) }
    private val fourier = Fourier(SIZE)
    /** How much of itself the window still covers, moved by so many samples: what is found there is made up for that. */
    private val cover: DoubleArray
    private val newest = DoubleArray(WINDOW)
    private val re = DoubleArray(SIZE)
    private val im = DoubleArray(SIZE)
    private val power = DoubleArray(SIZE / 2 + 1)

    private var heard = 0L
    private var inStep = 0
    private var half = -1
    /** How loud the newest tenth of a second is, without the rumble below a voice. */
    private var loud = 0.0
    private var before = 0.0
    private var clean = 0.0

    private val moments = ArrayDeque<Moment>()

    /** One look at the sound, fifty times a second. */
    private class Moment(val pitch: Double, val tone: Double, val level: Double)

    init {
        window.copyInto(re)
        cover = likeItself().copyOf()
    }

    /** Sound as it comes: [LiveSession.RATE], 16 bit, one channel, as many bytes as there are. Returns what was heard with them. */
    public fun hear(sound: ByteArray): List<Heard> = buildList {
        for (byte in sound) {
            if (half < 0) {
                half = byte.toInt() and 0xff
            } else {
                take(((byte.toInt() shl 8) or half) / 32768.0)?.let(::add)
                half = -1
            }
        }
    }

    private fun take(sample: Double): Heard? {
        clean = 0.95 * (clean + sample - before) // from about 200 Hz up
        before = sample
        loud += clean * clean
        newest[(heard % WINDOW).toInt()] = sample
        heard++
        if (++inStep < STEP) return null
        inStep = 0
        moments.addLast(look())
        if (moments.size > KEPT) moments.removeFirst()
        if (heard % (STEP * LOOKS) != 0L) return null
        val level = 10 * log10(max(1e-16, loud / (STEP * LOOKS)))
        loud = 0.0
        return Heard(speech(), whistle(), level.toFloat(), heard.toDouble() / LiveSession.RATE)
    }

    private fun look(): Moment {
        val first = (heard % WINDOW).toInt()
        var middle = 0.0
        for (i in 0 until WINDOW) middle += newest[i]
        middle /= WINDOW
        for (i in 0 until WINDOW) re[i] = (newest[(first + i) % WINDOW] - middle) * window[i]
        val self = likeItself()
        var all = 0.0
        for (k in bin(250.0)..bin(10_000.0)) all += power[k]
        return Moment(pitch(self), tone(all), 10 * log10(max(1e-16, all)))
    }

    /** How much the sound in [re] is like itself a little later, for every number of samples. Leaves its spectrum in [power]. */
    private fun likeItself(): DoubleArray {
        for (i in WINDOW until SIZE) re[i] = 0.0
        im.fill(0.0)
        fourier.run(re, im)
        for (k in 0..SIZE / 2) power[k] = re[k] * re[k] + im[k] * im[k]
        for (k in 0 until SIZE) { re[k] = power[if (k <= SIZE / 2) k else SIZE - k]; im[k] = 0.0 }
        fourier.run(re, im)
        return re
    }

    // A voice

    /** Of a voice, in Hz. 0: there is none. */
    private fun pitch(self: DoubleArray): Double {
        val all = self[0] / cover[0]
        if (all <= 1e-12) return 0.0
        fun like(lag: Int) = self[lag] / cover[lag] / all
        // The first that is about as good as the best: a voice is also like itself after two and three turns
        var best = 0.0
        for (lag in SHORTEST..LONGEST) best = max(best, like(lag))
        if (best < CLEAR) return 0.0
        var at = 2
        while (at <= LONGEST && !(like(at) >= 0.88 * best && like(at) >= like(at - 1) && like(at) > like(at + 1))) at++
        if (at !in SHORTEST..LONGEST) return 0.0 // higher than anybody talks
        val (a, b, c) = Triple(like(at - 1), like(at), like(at + 1))
        val curve = a - 2 * b + c
        return LiveSession.RATE / (at + if (curve < 0) 0.5 * (a - c) / curve else 0.0)
    }

    /** How much of the last half second has a pitch, if that moves as it does in a voice: the notes of music and a hum keep theirs. */
    private fun speech(): Double {
        val last = moments.takeLast(HALF).map { it.pitch }
        val steps = last.zipWithNext { a, b -> if (a > 0 && b > 0) abs(b / a - 1) else 1.0 }.filter { it < JUMP }
        if (steps.size < 4) return 0.0
        val moves = steps.count { it > STILL } / steps.size.toDouble()
        return min(1.0, last.count { it > 0 } / (VOICED * HALF)) * ((moves - 0.5) / 0.2).coerceIn(0.0, 1.0)
    }

    // A whistle

    /** Of the one tone that this is, in Hz. 0: it is more than that, or something else. */
    private fun tone(all: Double): Double {
        var top = bin(LOWEST)
        for (k in top..bin(HIGHEST)) if (power[k] > power[top]) top = k
        var own = 0.0
        val beside = max(5, (top * BESIDE).toInt()) // it may be on its way up or down
        for (k in top - beside..top + beside) own += power[k]
        if (all <= 1e-12 || own < PURE * all) return 0.0
        val (a, b, c) = Triple(ln(power[top - 1] + 1e-30), ln(power[top] + 1e-30), ln(power[top + 1] + 1e-30))
        val curve = a - 2 * b + c
        return (top + if (curve < 0) 0.5 * (a - c) / curve else 0.0) * LiveSession.RATE / SIZE
    }

    /**
     * Sure only when one tone was held for a moment, as loud at its end as at its beginning (a bell fades), and moving a little all
     * the while (a machine's doesn't). Less than half sure, when there are such tones without all that: between the notes of a tune.
     */
    private fun whistle(): Double {
        val last = moments.takeLast(HALF)
        var held = 0
        for (i in last.indices) {
            val isSame = i > 0 && last[i].tone > 0 && last[i - 1].tone > 0 && abs(last[i].tone / last[i - 1].tone - 1) < GLIDES
            held = if (isSame) held + 1 else if (last[i].tone > 0) 1 else 0
            if (held >= HELD && isWhistled(last.subList(i + 1 - HELD, i + 1))) return 1.0
        }
        return 0.6 * last.count { it.tone > 0 } / HALF
    }

    private fun isWhistled(held: List<Moment>): Boolean {
        val fades = held.maxOf { it.level } - held.takeLast(held.size / 3).map { it.level }.average()
        val inner = held.subList(2, held.size - 2).map { it.tone } // where it begins and ends isn't clear
        return fades < FADES && inner.max() - inner.min() > MOVES * inner.average()
    }

    private fun bin(hertz: Double) = (hertz * SIZE / LiveSession.RATE).toInt()

    private companion object {
        /** Every look takes in a twenty-fourth of a second: three turns of the deepest voice. */
        const val WINDOW = 1024
        const val SIZE = 2048

        /** From one look to the next, a fiftieth of a second. */
        const val STEP = LiveSession.RATE / 50
        const val LOOKS = 5
        const val HALF = 25
        const val KEPT = 75

        /** From 400 down to 70 times a second. */
        const val SHORTEST = LiveSession.RATE / 420
        const val LONGEST = LiveSession.RATE / 68
        const val CLEAR = 0.6

        /** From one look to the next: less is no movement, more is another sound. Half of the time a voice moves four times as much. */
        const val STILL = 0.005
        const val JUMP = 0.15

        /** So much of a voice has a pitch; the rest are its s and t and the gaps between words. */
        const val VOICED = 0.6

        const val LOWEST = 600.0
        const val HIGHEST = 4000.0
        const val PURE = 0.88
        const val BESIDE = 0.07

        /** So many looks: three tenths of a second. */
        const val HELD = 15

        /** From one look to the next. */
        const val GLIDES = 0.08

        /** In dB, from where it is loudest to its last third. */
        const val FADES = 5.0

        /** A tenth of a semitone. */
        const val MOVES = 0.006
    }
}

/** A Fourier transform in place, for a power of two. */
private class Fourier(private val size: Int) {
    private val cosines = DoubleArray(size / 2) { cos(2 * PI * it / size) }
    private val sines = DoubleArray(size / 2) { -sin(2 * PI * it / size) }

    fun run(re: DoubleArray, im: DoubleArray) {
        var j = 0
        for (i in 1 until size) {
            var bit = size shr 1
            while (j and bit != 0) { j = j xor bit; bit = bit shr 1 }
            j = j xor bit
            if (i < j) {
                val r = re[i]; re[i] = re[j]; re[j] = r
                val m = im[i]; im[i] = im[j]; im[j] = m
            }
        }
        var half = 1
        while (half < size) {
            val turn = size / (2 * half)
            for (start in 0 until size step 2 * half) for (k in 0 until half) {
                val a = start + k
                val b = a + half
                val r = re[b] * cosines[k * turn] - im[b] * sines[k * turn]
                val m = re[b] * sines[k * turn] + im[b] * cosines[k * turn]
                re[b] = re[a] - r; im[b] = im[a] - m
                re[a] += r; im[a] += m
            }
            half *= 2
        }
    }
}
