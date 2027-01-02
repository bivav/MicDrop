package com.bivav.micdrop.core

import java.io.File
import javax.sound.sampled.AudioSystem
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals

class WavFileTest {
    /** Java's own reader says what is in it, also when the app was killed before the end. */
    @Test fun isCompleteAfterEveryWrite() {
        val file = File.createTempFile("sound", ".wav").apply { deleteOnExit(); writeText("something longer that was there before, ".repeat(9)) }
        val wav = WavFile(file, 16_000)
        val samples = shortArrayOf(0, 1, -1, Short.MAX_VALUE, Short.MIN_VALUE, 300)
        for (times in 1..3) {
            wav.write(samples, 5)
            AudioSystem.getAudioInputStream(file).use { sound ->
                assertEquals(16_000f, sound.format.sampleRate)
                assertEquals(listOf(1, 16), listOf(sound.format.channels, sound.format.sampleSizeInBits))
                assertEquals(5L * times, sound.frameLength)
                val bytes = sound.readAllBytes()
                val read = ShortArray(bytes.size / 2) { ((bytes[it * 2].toInt() and 0xFF) or (bytes[it * 2 + 1].toInt() shl 8)).toShort() }
                assertContentEquals(ShortArray(5 * times) { samples[it % 5] }, read)
            }
        }
        wav.write(byteArrayOf(1, 2, 3, 4)) // as a microphone gives it
        AudioSystem.getAudioInputStream(file).use { assertEquals(17L, it.frameLength) }
        wav.close()
        assertEquals(44L + 34, file.length())
    }
}
