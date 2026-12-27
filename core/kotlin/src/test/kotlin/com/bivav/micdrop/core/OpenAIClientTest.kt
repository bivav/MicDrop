package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Prompts
import java.io.File
import java.net.ServerSocket
import java.util.concurrent.TimeUnit
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import mockwebserver3.MockResponse
import mockwebserver3.SocketEffect
import okhttp3.Headers.Companion.headersOf
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient

class OpenAIClientTest {
    private val openAI = FakeOpenAI()
    private val client = openAI.client()
    private val audio = File(temporaryFolder(), "a").apply { writeText("AUDIO") }

    @AfterTest fun stop() = openAI.close()

    @Test fun transcribeSendsTheRecordingAndTheHint() = runBlocking {
        assertEquals("hey so um yeah", client.transcribe(audio, "audio/ogg"))
        val request = openAI.seen.single()
        assertEquals("POST ${FakeOpenAI.TRANSCRIBE} Bearer sk-test", "${request.method} ${request.path} ${request.key}")
        for (part in listOf("gpt-transcribe", "json", Prompts.transcription, "AUDIO", "filename=\"audio.ogg\"")) assertContains(request.body, part)
        assertFalse("name=\"language\"" in request.body)
        client.transcribe(audio, "audio/mp4")
        assertContains(openAI.seen.last().body, "filename=\"audio.m4a\"")
        client.transcribe(audio, "audio/wav")
        assertContains(openAI.seen.last().body, "filename=\"audio.wav\"")
        client.transcribe(audio, "audio/mpeg", seconds = 300.0)
        assertContains(openAI.seen.last().body, "filename=\"audio.mp3\"")
    }

    @Test fun aBlankTranscriptIsEmptyAndAStrangeAnswerAnError() = runBlocking {
        openAI.transcript = MockResponse(body = """{"text":"  \n"}""")
        assertEquals("", client.transcribe(audio, "audio/ogg"))
        openAI.transcript = MockResponse(body = "hey")
        assertFailsWith<DictationError.EmptyResponse> { client.transcribe(audio, "audio/ogg") }
        assertFailsWith<DictationError.EmptyResponse> { client.transcribe(File(audio.path + "-gone"), "audio/ogg") }
        Unit
    }

    @Test fun cleanupAndProofreadWrapTheText() = runBlocking {
        openAI.chat = FakeOpenAI.answer("  What time is it?\\n")
        assertEquals("What time is it?", client.cleanup("what time is it", "PROMPT"))
        assertContains(openAI.seen.last().body, """<transcript>\nwhat time is it\n</transcript>""")
        assertContains(openAI.seen.last().body, """"store":false""")
        client.proofread("i dont no")
        assertContains(openAI.seen.last().body, """<text>\ni dont no\n</text>""")
    }

    @Test fun withoutAKeyNothingIsSent() = runBlocking {
        for (key in listOf(null, "")) {
            assertFailsWith<DictationError.MissingKey> { openAI.client(key).transcribe(audio, "audio/ogg") }
            assertFailsWith<DictationError.MissingKey> { openAI.client(key).cleanup("x", "p") }
        }
        assertTrue(openAI.seen.isEmpty())
    }

    @Test fun savingAKeyTriesItOut() = runBlocking {
        client.validateKey()
        assertEquals(listOf("GET /v1/models", "POST ${FakeOpenAI.CHAT}"), openAI.seen.map { "${it.method} ${it.path}" })
        // The list of models can be read without credit.
        openAI.chat = FakeOpenAI.refusal(429, """{"error":{"code":"insufficient_quota"}}""")
        assertFailsWith<DictationError.NoCredit> { client.validateKey() }
        openAI.models = FakeOpenAI.refusal(401)
        assertFailsWith<DictationError.InvalidKey> { client.validateKey() }
        Unit
    }

    /** A redirect could send the key to another host. */
    @Test fun redirectsAreNotFollowed() = runBlocking {
        FakeOpenAI().use { other ->
            openAI.chat = MockResponse(code = 307, headers = headersOf("Location", other.url.toString()))
            assertEquals(307, assertFailsWith<DictationError.Server> { client.cleanup("x", "p") }.status)
            assertTrue(other.seen.isEmpty())
        }
    }

    @Test fun noConnection() = runBlocking {
        val nobody = "http://127.0.0.1:${ServerSocket(0).use { it.localPort }}/v1/".toHttpUrl()
        assertFailsWith<DictationError.Offline> { OpenAIClient(baseUrl = nobody) { "sk-test" }.cleanup("x", "p") }
        openAI.chat = MockResponse.Builder().onResponseStart(SocketEffect.CloseSocket()).build()
        assertFailsWith<DictationError.Offline> { client.cleanup("x", "p") }
        Unit
    }

    @Test fun aServerThatDoesNotAnswerIsATimeout() = runBlocking {
        val impatient = OkHttpClient.Builder().addInterceptor {
            it.withReadTimeout(100, TimeUnit.MILLISECONDS).proceed(it.request())
        }.build()
        openAI.chat = MockResponse.Builder().onResponseStart(SocketEffect.Stall).build()
        assertFailsWith<DictationError.Timeout> { OpenAIClient(impatient, openAI.url) { "sk-test" }.cleanup("x", "p") }
        Unit
    }

    @Test fun errorsNeverContainTheKey() = runBlocking {
        openAI.chat = FakeOpenAI.refusal(401, """{"error":{"message":"Incorrect API key provided: sk-test"}}""")
        val error = assertFailsWith<DictationError.InvalidKey> { client.cleanup("x", "p") }
        assertFalse("sk-test" in error.stackTraceToString())
    }
}
