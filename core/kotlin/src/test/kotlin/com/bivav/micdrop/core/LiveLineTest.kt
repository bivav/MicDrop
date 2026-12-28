package com.bivav.micdrop.core

import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.WebSocket
import okhttp3.WebSocketListener

/** Words that come while they are said, from a pretend OpenAI on this computer. */
class LiveLineTest {
    private val server = MockWebServer()
    private val heard = CopyOnWriteArrayList<String>()
    private val sound = CopyOnWriteArrayList<String>()
    private val settings = CopyOnWriteArrayList<String>()

    @AfterTest fun stop() = server.close()

    /** [streamed] with the first sound, [early] right before it, [final] after the last: null for no answer. */
    private fun finish(streamed: String, final: String?, early: String? = null, names: List<String> = emptyList()): LiveLine.Heard = runBlocking {
        val hasStreamed = CountDownLatch(1)
        server.enqueue(MockResponse.Builder().webSocketUpgrade(object : WebSocketListener() {
            private fun tell(socket: WebSocket, kind: String, name: String, text: String) {
                socket.send(buildJsonObject { put("type", "conversation.item.input_audio_transcription.$kind"); put(name, text) }.toString())
            }

            override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                webSocket.close(code, null)
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                val event = Json.parseToJsonElement(text).jsonObject
                when (event["type"]!!.jsonPrimitive.content) {
                    "session.update" -> settings += text
                    "input_audio_buffer.append" -> {
                        sound += event["audio"]!!.jsonPrimitive.content
                        if (hasStreamed.count == 0L) return
                        if (early != null) tell(webSocket, "completed", "transcript", early)
                        if (streamed.isNotEmpty()) tell(webSocket, "delta", "delta", streamed)
                        hasStreamed.countDown()
                    }
                    "input_audio_buffer.commit" -> if (final != null) tell(webSocket, "completed", "transcript", final)
                }
            }
        }).build())
        server.start()
        val line = OpenAILiveLine(OkHttpClient(), LiveSession.address(server.url("/v1/")), patience = 500, names = names) { "sk-made-up" }
        line.open { heard += it }
        line.add(ByteArray(LiveSession.PIECE + 100))
        assertTrue(hasStreamed.await(5, TimeUnit.SECONDS))
        if (streamed.isNotEmpty()) while (heard.isEmpty()) Thread.sleep(5)
        line.finish()
    }

    /** The final words can differ from those that came while it was said, even early on: they are the ones that count. */
    @Test fun theFinalWordsCount() {
        assertEquals(LiveLine.Heard("Um, so let's meet at six", true), finish("um so let's meet ", "Um, so let's meet at six"))
        assertEquals(listOf("um so let's meet "), heard.toList())
        val request = server.takeRequest()
        assertEquals("/v1/realtime?intent=transcription", request.target)
        assertEquals("Bearer sk-made-up", request.headers["Authorization"])
        assertEquals(2, sound.size) // the rest of the sound went out before the end
    }

    @Test fun itIsToldTheNames() {
        finish("um ", "Um", names = listOf("Lumbini", "<b>Patan"))
        assertTrue(settings.single().contains("\"Lumbini\",\"bPatan\"]"), settings.single())
    }

    @Test fun silenceIsWhole() = assertEquals(LiveLine.Heard("", true), finish("", ""))

    /** Words were heard, but the end says there were none: the recording is used. */
    @Test fun anEmptyEndIsNotBelieved() = assertEquals(false, finish("um so ", "").isWhole)

    /** Something ended before the dictation did: its end alone would be only the last part. */
    @Test fun anEndInBetweenIsNotTheWhole() = assertEquals(false, finish("um so ", "at six", early = "Um, so").isWhole)

    @Test fun noAnswerIsNotWaitedForForever() = assertEquals(LiveLine.Heard("um so ", false), finish("um so ", null))

    /** Nobody is there, or there is no key: it says so quickly, and the recording is used instead. */
    @Test fun aBrokenLineIsNoticed() = runBlocking {
        for (key in listOf("sk-made-up", null)) {
            val line = OpenAILiveLine(OkHttpClient(), LiveSession.address("http://127.0.0.1:9/v1/".toHttpUrl())) { key }
            line.open { }
            line.add(ByteArray(9_600))
            val start = System.nanoTime()
            assertEquals(LiveLine.Heard("", false), line.finish())
            assertTrue(System.nanoTime() - start < 3_000_000_000)
        }
    }
}
