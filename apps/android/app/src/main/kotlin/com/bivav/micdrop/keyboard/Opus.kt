package com.bivav.micdrop.keyboard

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaFormat
import android.media.MediaMuxer
import com.bivav.micdrop.core.WavFile
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer

/** Makes a WAV file that is already there as small as what [MicRecorder] records: an eighth to a twelfth of it. */
object Opus {
    const val MIME_TYPE = "audio/ogg"

    /** Plenty for speech, and quick to send. */
    const val BITS = 32_000

    /** @throws IOException when this phone can't */
    fun write(wav: File, out: File, rate: Int) {
        try {
            val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_OPUS, rate, 1).apply {
                setInteger(MediaFormat.KEY_BIT_RATE, BITS)
                setInteger(MediaFormat.KEY_PCM_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
            }
            val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_OPUS)
            try {
                codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                codec.start()
                val muxer = MediaMuxer(out.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_OGG)
                try {
                    Writing(codec, muxer, rate).run(ByteBuffer.wrap(wav.readBytes()).apply { position(minOf(WavFile.HEADER, limit())) })
                    muxer.stop()
                } finally {
                    muxer.release()
                }
            } finally {
                codec.release()
            }
        } catch (error: RuntimeException) { // what Android throws when it can't
            throw IOException(error)
        }
    }

    private class Writing(private val codec: MediaCodec, private val muxer: MediaMuxer, private val rate: Int) {
        private val info = MediaCodec.BufferInfo()
        private var track = -1
        private var fed = 0L

        fun run(sound: ByteBuffer) {
            var isFed = false
            var idle = 0
            while (true) {
                if (!isFed) isFed = feed(sound)
                when (val index = codec.dequeueOutputBuffer(info, WAIT)) {
                    MediaCodec.INFO_TRY_AGAIN_LATER -> if (++idle > MOST_WAITS) throw IOException("It hangs")
                    MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        track = muxer.addTrack(codec.outputFormat)
                        muxer.start()
                    }
                    else -> if (index >= 0) {
                        idle = 0
                        val piece = codec.getOutputBuffer(index)
                        val isSound = info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0
                        if (piece != null && isSound) muxer.writeSampleData(track, piece, info)
                        codec.releaseOutputBuffer(index, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                    }
                }
            }
        }

        /** True once all of it is in. */
        private fun feed(sound: ByteBuffer): Boolean {
            val index = codec.dequeueInputBuffer(WAIT)
            if (index < 0) return false
            val into = codec.getInputBuffer(index) ?: return false
            val count = minOf(into.remaining(), sound.remaining()) / 2 * 2
            val at = fed * 1_000_000 / (2L * rate)
            into.put(sound.slice(sound.position(), count))
            sound.position(sound.position() + count)
            fed += count
            val isLast = sound.remaining() < 2
            codec.queueInputBuffer(index, 0, count, at, if (isLast) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
            return isLast
        }
    }

    /** In millionths of a second. */
    private const val WAIT = 10_000L
    private const val MOST_WAITS = 300
}
