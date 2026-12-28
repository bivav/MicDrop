package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Prompts
import java.util.Base64
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import okhttp3.HttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener

/** What the app and OpenAI say to each other for words that come while they are being said. */
public object LiveSession {
    /** The sound: 16 bit, mono, this many times a second. */
    public const val RATE: Int = 24_000

    /** Bytes sent at once: a tenth of a second. */
    internal const val PIECE = 4_800

    internal fun address(server: HttpUrl): String =
        server.newBuilder().addPathSegment("realtime").addQueryParameter("intent", "transcription").build().toString().replaceFirst("http", "ws")

    /**
     * "low" because the fastest setting often gets the first word wrong. English is only a hint: it still hears other
     * languages, but without it and the words the model writes Hindi and Nepali in Hindi letters.
     */
    internal fun settings(words: List<String> = emptyList()): JsonObject = buildJsonObject {
        put("type", "session.update")
        putJsonObject("session") {
            put("type", "transcription")
            putJsonObject("audio") {
                putJsonObject("input") {
                    putJsonObject("format") {
                        put("type", "audio/pcm")
                        put("rate", RATE)
                    }
                    putJsonObject("transcription") {
                        put("model", "gpt-live-transcribe")
                        put("prompt", Prompts.transcription)
                        putJsonArray("keywords") {
                            val safe = words.filter { word -> word.none { it == '<' || it == '>' || it.isNewline() } }
                            for (word in Prompts.liveWords.split(", ") + safe) add(word)
                        }
                        putJsonArray("languages") { add("en") }
                        put("delay", "low")
                    }
                    put("turn_detection", JsonNull)
                }
            }
        }
    }

    internal fun sound(bytes: ByteArray): JsonObject = buildJsonObject {
        put("type", "input_audio_buffer.append")
        put("audio", Base64.getEncoder().encodeToString(bytes))
    }

    /** Nothing more is said. */
    internal val end: JsonObject = buildJsonObject { put("type", "input_audio_buffer.commit") }

    internal sealed interface Event {
        data class More(val text: String) : Event
        data class Whole(val text: String) : Event
        data object Problem : Event
        data object Other : Event
    }

    internal fun event(message: String): Event {
        val event = try {
            Json.parseToJsonElement(message) as? JsonObject
        } catch (_: SerializationException) {
            null
        } ?: return Event.Other
        fun text(name: String) = (event[name] as? JsonPrimitive)?.contentOrNull.orEmpty()
        return when (text("type")) {
            "conversation.item.input_audio_transcription.delta" -> Event.More(text("delta"))
            "conversation.item.input_audio_transcription.completed" -> Event.Whole(text("transcript"))
            "conversation.item.input_audio_transcription.failed", "error" -> Event.Problem
            else -> Event.Other
        }
    }
}

/**
 * Sound goes in while someone speaks, words come out. The recording is kept as well until all of them are there, so nothing
 * is lost when the line breaks.
 */
public interface LiveLine {
    /** Not [isWhole] when the line didn't work, or didn't answer. */
    public data class Heard(val text: String, val isWhole: Boolean)

    /** [onText] gets everything heard so far, each time there is more, on another thread. What was heard is never taken back. */
    public fun open(onText: (String) -> Unit)

    /** 16 bit, mono, [LiveSession.RATE]. */
    public fun add(sound: ByteArray)

    /** Nothing more is said: everything that was. */
    public suspend fun finish(): Heard

    public fun close()
}

/** [patience]: milliseconds without a word, after the last sound, that are too long. */
internal class OpenAILiveLine(
    http: OkHttpClient,
    private val address: String,
    private val patience: Long = 6_000,
    private val names: List<String> = emptyList(),
    private val readKey: () -> String?,
) : LiveLine {
    private val http = http.newBuilder().connectTimeout(10, TimeUnit.SECONDS).callTimeout(0, TimeUnit.SECONDS).build()
    private val last = CompletableDeferred<LiveLine.Heard>()

    // Only with the lock
    private var socket: WebSocket? = null
    private var sound = ByteArray(0) // not sent yet
    private var text = ""
    private var isFinishing = false
    private var endedEarly = false
    private var news = 0

    override fun open(onText: (String) -> Unit) {
        val key = readKey()?.ifEmpty { null } ?: return answer(isWhole = false)
        synchronized(this) {
            if (socket != null || last.isCompleted) return
            socket = http.newWebSocket(Request.Builder().url(address).header("Authorization", "Bearer $key").build(), Listener(onText))
            send(LiveSession.settings(SpokenNames.clean(names)))
        }
    }

    override fun add(sound: ByteArray): Unit = synchronized(this) {
        if (last.isCompleted || isFinishing) return
        this.sound += sound
        sendSound(LiveSession.PIECE)
    }

    override suspend fun finish(): LiveLine.Heard {
        synchronized(this) {
            isFinishing = true
            if (socket == null) answer(isWhole = false)
            sendSound(2)
            send(LiveSession.end)
        }
        while (true) {
            val before = synchronized(this) { news }
            withTimeoutOrNull(patience) { last.await() }?.let { return it }
            if (synchronized(this) { news } == before) answer(isWhole = false)
        }
    }

    override fun close(): Unit = answer(isWhole = false)

    private fun sendSound(least: Int) {
        while (sound.size >= least) {
            send(LiveSession.sound(sound.copyOf(minOf(sound.size, LiveSession.PIECE))))
            sound = sound.copyOfRange(minOf(sound.size, LiveSession.PIECE), sound.size)
        }
    }

    private fun send(event: JsonObject) {
        socket?.send(event.toString())
    }

    private fun answer(isWhole: Boolean): Unit = synchronized(this) {
        last.complete(LiveLine.Heard(text, isWhole))
        sound = ByteArray(0)
        if (isWhole) socket?.close(1000, null) else socket?.cancel()
        socket = null
    }

    private inner class Listener(val onText: (String) -> Unit) : WebSocketListener() {
        override fun onMessage(webSocket: WebSocket, text: String) {
            val line = this@OpenAILiveLine
            val soFar = synchronized(line) {
                if (last.isCompleted) return
                news++
                when (val event = LiveSession.event(text)) {
                    is LiveSession.Event.More -> {
                        line.text += event.text
                        line.text
                    }
                    is LiveSession.Event.Whole -> {
                        // Before `finish` it is only the end of a part, and the last one isn't all of it either
                        if (!isFinishing) endedEarly = true
                        // The final words count, also where they differ from those that came while it was said
                        else if (endedEarly || event.text.isEmpty() && line.text.isNotEmpty()) answer(isWhole = false)
                        else {
                            line.text = event.text
                            answer(isWhole = true)
                        }
                        null
                    }
                    LiveSession.Event.Problem -> {
                        answer(isWhole = false)
                        null
                    }
                    LiveSession.Event.Other -> null
                }
            }
            if (soFar != null) onText(soFar)
        }

        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) = answer(isWhole = false)

        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) = answer(isWhole = false)
    }
}
