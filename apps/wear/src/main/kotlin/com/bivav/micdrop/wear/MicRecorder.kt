package com.bivav.micdrop.wear

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.MediaRecorder
import android.os.SystemClock
import java.io.File
import java.io.IOException
import kotlin.math.sqrt

/** The watch's microphone, into a small file that is read and deleted when it stops. Nothing of it is kept on the watch after. */
class MicRecorder(private val context: Context) : Recorder {
    private var recorder: MediaRecorder? = null
    private var startedAt = 0L
    private val file get() = File(context.cacheDir, "dictation.m4a")

    override val level: Float
        get() {
            val loudest = recorder?.maxAmplitude ?: return 0f
            return (sqrt(loudest / 32767f) * 1.4f).coerceIn(0f, 1f)
        }

    override fun start(): Boolean {
        if (context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) return false
        cancel()
        val made = MediaRecorder(context)
        return try {
            made.setAudioSource(MediaRecorder.AudioSource.MIC)
            made.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            made.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            made.setAudioChannels(1)
            made.setAudioSamplingRate(RATE)
            made.setAudioEncodingBitRate(BITS)
            made.setOutputFile(file)
            made.prepare()
            made.start()
            recorder = made
            startedAt = SystemClock.elapsedRealtime()
            true
        } catch (_: IOException) {
            made.release()
            false
        } catch (_: RuntimeException) {
            made.release()
            false
        }
    }

    override fun stop(): Recording? {
        val made = recorder ?: return null
        recorder = null
        val seconds = (SystemClock.elapsedRealtime() - startedAt) / 1000.0
        val isWhole = try {
            made.stop()
            true
        } catch (_: RuntimeException) {
            false // too short to hold anything
        } finally {
            made.release()
        }
        val sound = if (isWhole) file.readBytes() else null
        file.delete()
        return sound?.let { Recording(it, seconds) }
    }

    override fun cancel() {
        val made = recorder ?: return
        recorder = null
        try {
            made.stop()
        } catch (_: RuntimeException) {
            // nothing was recorded
        } finally {
            made.release()
        }
        file.delete()
    }

    companion object {
        /** What it makes: AAC in an MPEG-4 file, as OpenAI takes it. */
        const val MIME_TYPE = "audio/mp4"
        private const val RATE = 16_000
        private const val BITS = 32_000
    }
}
