package com.bivav.micdrop.mochi

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * The sound of the mic drop: soft and low, with a little knock so that small speakers play it too, and once more when it bounces.
 * One of the phone's short sounds: silent when the phone is, and it never stops music.
 */
class Thud(again: Double) {
    private val track: AudioTrack? = try {
        val sound = wave(again)
        AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
            .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(RATE)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
            .setTransferMode(AudioTrack.MODE_STATIC).setBufferSizeInBytes(sound.size * 2).build()
            .also { it.write(sound, 0, sound.size) }
    } catch (_: RuntimeException) {
        null // no free place among the phone's sounds: it lands without one
    }

    fun play() {
        if (track?.state != AudioTrack.STATE_INITIALIZED) return
        if (track.playState != AudioTrack.PLAYSTATE_STOPPED) track.stop()
        track.reloadStaticData()
        track.play()
    }

    fun close() {
        track?.release()
    }

    companion object {
        const val RATE = 44_100

        fun wave(again: Double): ShortArray {
            fun knock(t: Double): Double {
                if (t < 0) return 0.0
                val deep = sin(2 * PI * (72 * t + 95 * (1 - exp(-t * 34)) / 34)) * exp(-t * 17)
                return 0.62 * deep + 0.30 * sin(2 * PI * 236 * t) * exp(-t * 34) + 0.10 * sin(2 * PI * 900 * t) * exp(-t * 160)
            }
            val count = ((again + 0.3) * RATE).toInt()
            return ShortArray(count) { i ->
                val t = i.toDouble() / RATE
                val end = min(1.0, (count - i) / 400.0)
                ((0.55 * end * (knock(t) + 0.3 * knock(t - again))).coerceIn(-1.0, 1.0) * 32_000).roundToInt().toShort()
            }
        }
    }
}
