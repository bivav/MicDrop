package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioRecordingConfiguration
import android.media.MediaCodecList
import android.media.MediaFormat
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import com.bivav.micdrop.core.LiveSession
import com.bivav.micdrop.core.WavFile
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executor
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.abs
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

/**
 * Records speech as Opus in an Ogg file. Where a phone can't make Opus, it is WAV, which needs nothing
 * but is eight times as big, and so it is when the sound is needed while it is said. Both are complete at any moment: a crash
 * loses at most the last second.
 */
class MicRecorder(private val context: Context, private val files: CoroutineDispatcher, private val usesOpus: Boolean = makesOpus) : Recorder {
    override fun mimeType(isLive: Boolean) = if (usesOpus && !isLive) Opus.MIME_TYPE else "audio/wav"
    private val audio = context.getSystemService(AudioManager::class.java)

    /** Everything about the microphone is said on the main thread. */
    private val main: Executor = context.mainExecutor

    override suspend fun start(file: File, onSound: ((ByteArray) -> Unit)?, onStopped: () -> Unit): Recording = withContext(files) {
        when {
            onSound != null -> startWav(file, LiveSession.RATE, onSound, onStopped)
            usesOpus -> startOpus(file, onStopped)
            else -> startWav(file, WAV_RATE, null, onStopped)
        }
    }

    override suspend fun listen(onSound: (ByteArray) -> Unit, onStopped: () -> Unit): Recording =
        withContext(files) { startWav(null, LiveSession.RATE, onSound, onStopped) }

    override fun shrink(wav: File, small: File): String? {
        if (!usesOpus) return null
        return try {
            Opus.write(wav, small, LiveSession.RATE)
            Opus.MIME_TYPE
        } catch (_: IOException) {
            null
        }
    }

    /** Android doesn't stop a recording when a call or another app takes the microphone: it goes on in silence. */
    private fun whenSilenced(onStopped: () -> Unit) = object : AudioManager.AudioRecordingCallback() {
        override fun onRecordingConfigChanged(configs: List<AudioRecordingConfiguration>) {
            if (configs.any { it.isClientSilenced }) onStopped()
        }
    }

    /** What records now, but for "Hey Google", which always waits. */
    private fun sessions(configs: List<AudioRecordingConfiguration> = audio.activeRecordingConfigurations) =
        configs.filter { it.clientAudioSource != PhoneAround.HOTWORD }.map { it.clientAudioSessionId }.toSet()

    /**
     * Another app begins to record, a voice message say. With two that do, only one hears something, and that could be the keyboard, which
     * nobody asked to listen.
     */
    private fun whenOthersRecord(ours: Int, before: Set<Int>, onStopped: () -> Unit) = object : AudioManager.AudioRecordingCallback() {
        override fun onRecordingConfigChanged(configs: List<AudioRecordingConfiguration>) {
            if ((sessions(configs) - before - ours).isNotEmpty()) onStopped()
        }
    }

    private fun startOpus(file: File, onStopped: () -> Unit): Recording {
        val recorder = MediaRecorder(context)
        try {
            recorder.setAudioSource(MediaRecorder.AudioSource.VOICE_RECOGNITION)
            recorder.setOutputFormat(MediaRecorder.OutputFormat.OGG)
            recorder.setAudioEncoder(MediaRecorder.AudioEncoder.OPUS)
            recorder.setAudioSamplingRate(48_000)
            recorder.setAudioChannels(1)
            recorder.setAudioEncodingBitRate(Opus.BITS)
            recorder.setOutputFile(file)
            recorder.setOnErrorListener { _, _, _ -> main.execute(onStopped) }
            recorder.prepare()
            recorder.registerAudioRecordingCallback(main, whenSilenced(onStopped))
            recorder.start()
        } catch (error: RuntimeException) { // what Android throws when the microphone is taken or not allowed
            recorder.release()
            throw IOException(error)
        } catch (error: IOException) {
            recorder.release()
            throw error
        }
        return Running(recorder)
    }

    private inner class Running(private val recorder: MediaRecorder) : Recording {
        private var isOver = false

        override suspend fun level(): Float = withContext(files) {
            synchronized(this@Running) {
                if (isOver) 0f else recorder.maxAmplitude / 32_768f * PEAK_TO_AVERAGE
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

    @SuppressLint("MissingPermission") // asked for before every dictation, and refused below without it
    private fun startWav(file: File?, rate: Int, onSound: ((ByteArray) -> Unit)?, onStopped: () -> Unit): Recording {
        val smallest = AudioRecord.getMinBufferSize(rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        if (smallest <= 0) throw IOException("No microphone")
        val microphone = try {
            AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, maxOf(smallest, rate * 2))
        } catch (error: IllegalArgumentException) {
            throw IOException(error)
        }
        try {
            if (microphone.state != AudioRecord.STATE_INITIALIZED) throw IOException("The microphone is taken or not allowed")
            microphone.registerAudioRecordingCallback(main, whenSilenced(onStopped))
            val others = if (file == null) whenOthersRecord(microphone.audioSessionId, sessions(), onStopped) else null
            microphone.startRecording()
            if (microphone.recordingState != AudioRecord.RECORDSTATE_RECORDING) throw IOException("The microphone is taken")
            others?.let { audio.registerAudioRecordingCallback(it, Handler(Looper.getMainLooper())) }
            return RunningWav(microphone, file?.let { WavFile(it, rate) }, rate, onSound, others) { main.execute(onStopped) }.apply { start() }
        } catch (error: IllegalStateException) {
            microphone.release()
            throw IOException(error)
        } catch (error: IOException) {
            microphone.release()
            throw error
        }
    }

    private inner class RunningWav(
        private val microphone: AudioRecord, private val wav: WavFile?, private val rate: Int, private val onSound: ((ByteArray) -> Unit)?,
        private val others: AudioManager.AudioRecordingCallback?, private val failed: () -> Unit,
    ) : Recording {
        private val loudest = AtomicInteger()
        @Volatile private var isOver = false
        private val listening = Thread(::listen, "microphone")

        fun start() = listening.start()

        private fun listen() {
            val samples = ShortArray(rate / 10)
            try {
                while (!isOver) {
                    val count = microphone.read(samples, 0, samples.size)
                    if (count < 0) throw IOException("The microphone stopped: $count")
                    wav?.write(samples, count)
                    onSound?.invoke(bytes(samples, count))
                    val peak = (0 until count).maxOfOrNull { abs(samples[it].toInt()) } ?: 0
                    loudest.accumulateAndGet(peak, ::maxOf)
                }
            } catch (_: IOException) { // also when the storage is full
                if (!isOver) failed()
            }
        }

        private fun bytes(samples: ShortArray, count: Int) =
            ByteBuffer.allocate(2 * count).order(ByteOrder.LITTLE_ENDIAN).apply { asShortBuffer().put(samples, 0, count) }.array()

        override suspend fun level(): Float = loudest.getAndSet(0) / 32_768f * PEAK_TO_AVERAGE

        override suspend fun stop() = withContext(files) {
            synchronized(this@RunningWav) {
                if (isOver) return@synchronized
                isOver = true // the last tenth of a second is still written
                others?.let(audio::unregisterAudioRecordingCallback)
                listening.join(500)
                try {
                    microphone.stop() // wakes it up, should it still wait for sound
                } catch (_: IllegalStateException) {
                    // It had stopped by itself.
                }
                listening.join()
                microphone.release()
                try {
                    wav?.close()
                } catch (_: IOException) {
                    // Everything heard is already in the file.
                }
            }
        }
    }

    companion object {
        /** Asked once: it can't change. */
        val makesOpus by lazy {
            MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.any { codec ->
                codec.isEncoder && codec.supportedTypes.any { it.equals(MediaFormat.MIMETYPE_AUDIO_OPUS, ignoreCase = true) }
            }
        }

        /** Plenty for speech. */
        private const val WAV_RATE = 16_000

        /** Android gives the loudest moment. Speech is on average about 10 dB below it, which is what iPhone gives. */
        private const val PEAK_TO_AVERAGE = 0.32f
    }
}
