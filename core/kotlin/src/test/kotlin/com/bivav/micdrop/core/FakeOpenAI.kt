package com.bivav.micdrop.core

import java.nio.file.Files
import java.util.concurrent.CountDownLatch
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.TimeUnit
import mockwebserver3.Dispatcher
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import mockwebserver3.RecordedRequest

/** Stands in for OpenAI on this computer. */
internal class FakeOpenAI : AutoCloseable {
    class Seen(val method: String, val path: String, val key: String?, val body: String)

    var transcript = MockResponse(body = """{"text":"hey so um yeah"}""")
    var chat = answer("Hey, yeah.")
    var models = MockResponse(body = "{}")
    val seen = CopyOnWriteArrayList<Seen>()

    /** When set, a transcription is only answered after this opens. */
    var gate: CountDownLatch? = null
    val transcribing = CountDownLatch(1)

    /** The same for a chat. */
    var chatGate: CountDownLatch? = null
    val chatting = CountDownLatch(1)

    private val server = MockWebServer().apply {
        dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.url.encodedPath
                seen += Seen(request.method, path, request.headers["Authorization"], request.body?.utf8().orEmpty())
                return when (path) {
                    TRANSCRIBE -> {
                        transcribing.countDown()
                        gate?.await(10, TimeUnit.SECONDS)
                        transcript
                    }
                    CHAT -> {
                        chatting.countDown()
                        chatGate?.await(10, TimeUnit.SECONDS)
                        chat
                    }
                    else -> models
                }
            }
        }
        start()
    }
    val url get() = server.url("/v1/")

    fun client(key: String? = "sk-test") = OpenAIClient(baseUrl = url) { key }

    override fun close() = server.close()

    companion object {
        const val TRANSCRIBE = "/v1/audio/transcriptions"
        const val CHAT = "/v1/chat/completions"

        fun answer(text: String) = MockResponse(body = """{"choices":[{"message":{"content":"$text"}}]}""")
        fun refusal(status: Int, body: String = "") = MockResponse(code = status, body = body)
    }
}

internal fun temporaryFolder() = Files.createTempDirectory("micdrop").toFile().apply { deleteOnExit() }
