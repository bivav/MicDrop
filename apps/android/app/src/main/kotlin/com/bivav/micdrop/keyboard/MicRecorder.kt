package com.bivav.micdrop.keyboard

import android.content.Context
import android.media.AudioManager
import android.media.AudioRecordingConfiguration
import android.media.MediaRecorder
import android.os.Build
import java.io.File
import java.io.IOException
import java.util.concurrent.Executor
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

/** Records speech as Opus in an Ogg file, which is complete at any moment: a crash loses at most the last second. */
class MicRecorder(private val context: Context, private val files: CoroutineDispatcher) : Recorder {
    override val mimeType = "audio/ogg"

    /** Everything about the microphone is said on the main thread. */
    private val main: Executor = context.mainExecutor

    override suspend fun start(file: File, onStopped: () -> Unit): Recording = withContext(files) {
        val recorder = newRecorder()
        try {
            recorder.setAudioSource(MediaRecorder.AudioSource.VOICE_RECOGNITION)
            recorder.setOutputFormat(MediaRecorder.OutputFormat.OGG)
            recorder.setAudioEncoder(MediaRecorder.AudioEncoder.OPUS)
            recorder.setAudioSamplingRate(48_000)
            recorder.setAudioChannels(1)
            recorder.setAudioEncodingBitRate(32_000) // plenty for speech, and quick to send
            recorder.setOutputFile(file)
            recorder.setOnErrorListener { _, _, _ -> main.execute(onStopped) }
            recorder.prepare()
            // Android doesn't stop a recording when a call or another app takes the microphone: it goes on in silence.
            recorder.registerAudioRecordingCallback(main, object : AudioManager.AudioRecordingCallback() {
                override fun onRecordingConfigChanged(configs: List<AudioRecordingConfiguration>) {
                    if (configs.any { it.isClientSilenced }) onStopped()
                }
            })
            recorder.start()
        } catch (error: RuntimeException) { // what Android throws when the microphone is taken or not allowed
            recorder.release()
            throw IOException(error)
        } catch (error: IOException) {
            recorder.release()
            throw error
        }
        Running(recorder)
    }

    private fun newRecorder() =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) MediaRecorder(context) else @Suppress("DEPRECATION") MediaRecorder()

    private inner class Running(private val recorder: MediaRecorder) : Recording {
        private var isOver = false

        override suspend fun level(): Float = withContext(files) {
            synchronized(this@Running) {
                // Android gives the loudest moment. Speech is on average about 10 dB below it, which is what iPhone gives.
                if (isOver) 0f else recorder.maxAmplitude / 32_768f * 0.32f
            }
        }

        override suspend fun stop() = withContext(files) {
            synchronized(this@Running) {
                if (isOver) return@synchronized
                isOver = true
                try {
                    recorder.stop()
                } catch (_: RuntimeException) {
                    // Nothing was recorded yet. The file is too small to be used.
                }
                recorder.release()
            }
        }
    }
}
