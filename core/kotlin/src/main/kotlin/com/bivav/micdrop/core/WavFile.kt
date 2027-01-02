package com.bivav.micdrop.core

import java.io.Closeable
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Sound without compression: one channel of 16-bit samples. The file is complete after every [write]. */
public class WavFile(file: File, private val sampleRate: Int) : Closeable {
    private val out = RandomAccessFile(file, "rw")
    private var soundBytes = 0

    init {
        out.setLength(0)
        out.write(header())
    }

    public fun write(samples: ShortArray, count: Int) {
        val bytes = ByteBuffer.allocate(count * 2).order(ByteOrder.LITTLE_ENDIAN)
        for (i in 0 until count) bytes.putShort(samples[i])
        write(bytes.array())
    }

    /** The same as bytes, the lower one of each sample first. */
    public fun write(sound: ByteArray) {
        out.write(sound)
        soundBytes += sound.size
        // The two places that say how long it is.
        val end = out.filePointer
        out.seek(0)
        out.write(header())
        out.seek(end)
    }

    override fun close(): Unit = out.close()

    private fun header() = ByteBuffer.allocate(HEADER).order(ByteOrder.LITTLE_ENDIAN).apply {
        put("RIFF".encodeToByteArray()).putInt(HEADER - 8 + soundBytes).put("WAVE".encodeToByteArray())
        put("fmt ".encodeToByteArray()).putInt(16)
        putShort(1).putShort(1) // not compressed, one channel
        putInt(sampleRate).putInt(sampleRate * 2)
        putShort(2).putShort(16) // bytes and bits of a sample
        put("data".encodeToByteArray()).putInt(soundBytes)
    }.array()

    public companion object {
        /** So many bytes come before the sound. */
        public const val HEADER: Int = 44
    }
}
