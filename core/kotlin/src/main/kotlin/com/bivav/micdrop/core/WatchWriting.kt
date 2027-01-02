package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Strings
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json

/** What the watch asks the phone to write, with its recording. [language]: null for the one it was said in. */
@Serializable
public data class WatchAsk(
    val isRaw: Boolean,
    val language: WritingLanguage? = null,
    val seconds: Double,
    val mimeType: String = "audio/mp4",
)

/** What the phone answers. */
@Serializable
public sealed interface WatchReply {
    @Serializable @SerialName("text")
    public data class Text(val text: String) : WatchReply

    /** There is no OpenAI key on the phone: nothing was sent. */
    @Serializable @SerialName("noKey")
    public data object NoKey : WatchReply

    @Serializable @SerialName("failed")
    public data class Failed(val message: String) : WatchReply
}

/**
 * How the watch and the phone talk over the watch's link: the ask and its recording one way, the answer the other. See "The phone
 * writes" in `shared/features/wear.md`. The key never goes to the watch.
 */
public object WatchLink {
    /** What MicDrop on the phone says it can do, for the watch to find it. */
    public const val CAPABILITY: String = "micdrop_writes"
    public const val PATH: String = "/micdrop/write"

    /** No recording from the watch is bigger: 10 minutes at the watch's 32 kbit/s is about 2.4 MB. */
    private const val LARGEST = 16 * 1024 * 1024
    private val json = Json { ignoreUnknownKeys = true }

    public fun send(ask: WatchAsk, sound: ByteArray, out: OutputStream) {
        val data = DataOutputStream(out)
        put(data, json.encodeToString(WatchAsk.serializer(), ask).encodeToByteArray())
        put(data, sound)
        data.flush()
    }

    public fun receive(input: InputStream): Pair<WatchAsk, ByteArray> {
        val data = DataInputStream(input)
        val ask = decode { json.decodeFromString(WatchAsk.serializer(), take(data).decodeToString()) }
        return ask to take(data)
    }

    public fun answer(reply: WatchReply, out: OutputStream) {
        val data = DataOutputStream(out)
        put(data, json.encodeToString(WatchReply.serializer(), reply).encodeToByteArray())
        data.flush()
    }

    public fun answerFrom(input: InputStream): WatchReply = decode { json.decodeFromString(WatchReply.serializer(), take(DataInputStream(input)).decodeToString()) }

    private fun put(data: DataOutputStream, bytes: ByteArray) {
        data.writeInt(bytes.size)
        data.write(bytes)
    }

    private fun take(data: DataInputStream): ByteArray {
        val size = data.readInt()
        if (size !in 0..LARGEST) throw IOException("Not from MicDrop")
        return ByteArray(size).also { data.readFully(it) }
    }

    private fun <T> decode(read: () -> T): T = try {
        read()
    } catch (_: SerializationException) {
        throw IOException("Not from MicDrop")
    } catch (_: IllegalArgumentException) {
        throw IOException("Not from MicDrop")
    }
}

/**
 * MicDrop on the phone writing what was said on the watch: as a dictation on the phone, with its key, settings and History. See
 * "The phone writes" in `shared/features/wear.md`.
 */
public class WatchWriting(
    private val history: HistoryStore,
    private val settings: SettingsStore,
    private val pipeline: (AppSettings) -> DictationPipeline,
    private val hasKey: () -> Boolean,
    private val now: () -> Long = System::currentTimeMillis,
) {
    public suspend fun write(ask: WatchAsk, sound: ByteArray): WatchReply {
        if (!hasKey()) return WatchReply.NoKey
        // The language chosen on the watch, for this one: the phone's own choice stays as it is.
        val settings = settings.load().copy(writesIn = ask.language)
        val isRaw = ask.isRaw || settings.style == WritingStyle.RAW
        val id = try {
            val record = history.begin(ask.mimeType, isRaw, now())
            history.audioFile(record.id).writeBytes(sound)
            history.update(record.copy(seconds = ask.seconds, status = DictationRecord.Status.PENDING))
            record.id
        } catch (_: IOException) {
            return WatchReply.Failed(Strings.Message.storageUnavailable)
        }
        val reply = when (val outcome = pipeline(settings).process(id)) {
            is PipelineOutcome.Insert -> WatchReply.Text(outcome.text)
            is PipelineOutcome.Failed -> WatchReply.Failed(outcome.error.message.orEmpty())
            else -> WatchReply.Failed(Strings.Message.nothingHeard)
        }
        val record = history.all().find { it.id == id }
        val done = record?.status == DictationRecord.Status.DONE || record?.status == DictationRecord.Status.EMPTY
        if (done && (!settings.keepsHistory || record.status == DictationRecord.Status.EMPTY)) history.delete(id)
        return reply
    }
}
