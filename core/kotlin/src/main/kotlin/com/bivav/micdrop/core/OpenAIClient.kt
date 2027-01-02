package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Prompts
import com.bivav.micdrop.core.generated.Strings
import java.io.File
import java.io.IOException
import java.io.InterruptedIOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import okhttp3.Call
import okhttp3.Callback
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.MultipartBody
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.asRequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response

/** Why a request to OpenAI gave nothing. [message] is what the keyboard shows after a dictation. */
public sealed class DictationError(override val message: String) : Exception(message) {
    public object MissingKey : DictationError(Strings.Message.addKey)
    public object InvalidKey : DictationError(Strings.Message.keyRejected)
    public object Offline : DictationError(Strings.Message.offlineSaved)
    public object Timeout : DictationError(Strings.Message.slowSaved)
    public class Server(public val status: Int) : DictationError(Strings.Message.errorSaved)
    public object EmptyResponse : DictationError(Strings.Message.nothingHeard)

    /** The OpenAI account has no credit left. */
    public object NoCredit : DictationError(Strings.Message.noCreditSaved)

    /** The account reached the limit its owner set. */
    public object SpendLimit : DictationError(Strings.Message.spendLimitSaved)

    /** Too many requests, or OpenAI is overloaded. */
    public object Busy : DictationError(Strings.Message.busySaved)

    /** The key works, but may not use the models. */
    public object NotAllowed : DictationError(Strings.Message.keyNotAllowed)
    public object UnsupportedPlace : DictationError(Strings.Message.unsupportedPlace)

    // No stack trace: these say something to the user, and tell a developer nothing the type doesn't.
    override fun fillInStackTrace(): Throwable = this
}

/**
 * The requests to OpenAI. The key goes to [baseUrl] only: redirects aren't followed, and nothing is logged or cached.
 * [readKey] is asked for the key each time, so it isn't kept in memory for longer than a request.
 */
public class OpenAIClient(
    http: OkHttpClient = OkHttpClient(),
    private val baseUrl: HttpUrl = "https://api.openai.com/v1/".toHttpUrl(),
    private val transcriptionModel: String = "gpt-transcribe",
    private val cleanupModel: String = "gpt-6-luna",
    private val readKey: () -> String?,
) {
    private val http = http.newBuilder().followRedirects(false).followSslRedirects(false).cache(null).build()

    /**
     * [names]: see [SpokenNames]. [languages]: what can be spoken, or none to leave it open. When OpenAI refuses the request, it
     * is sent again without the languages, and then without the names: no dictation is lost to a hint.
     * @throws DictationError
     */
    public suspend fun transcribe(
        audio: File, mimeType: String, names: List<String> = emptyList(), languages: List<String> = emptyList(),
    ): String {
        var known = SpokenNames.clean(names)
        var expected = languages
        while (true) {
            try {
                return listen(audio, mimeType, known, expected)
            } catch (error: DictationError.Server) {
                if (error.status != 400 || known.isEmpty() && expected.isEmpty()) throw error
                if (expected.isEmpty()) known = emptyList() else expected = emptyList()
            }
        }
    }

    private suspend fun listen(audio: File, mimeType: String, names: List<String>, languages: List<String>): String {
        if (!audio.exists()) throw DictationError.EmptyResponse
        val body = MultipartBody.Builder().setType(MultipartBody.FORM)
            .addFormDataPart("model", transcriptionModel)
            .addFormDataPart("response_format", "json")
            .addFormDataPart("prompt", Prompts.transcription)
            .apply { for (name in names) addFormDataPart("keywords[]", name) }
            .apply { for (language in languages) addFormDataPart("languages[]", language) }
            .addFormDataPart("file", "audio.${ending(mimeType)}", audio.asRequestBody(mimeType.toMediaType()))
            .build()
        val reply = send(request("audio/transcriptions").post(body), transcriptionTimeout(audio.length()))
        return decode<Transcription>(reply)?.text?.trimmed() ?: throw DictationError.EmptyResponse
    }

    /** OpenAI goes by the name of the file. */
    private fun ending(mimeType: String) = when {
        "ogg" in mimeType -> "ogg"
        "wav" in mimeType -> "wav"
        else -> "m4a"
    }

    /** @throws DictationError */
    public suspend fun cleanup(transcript: String, prompt: String): String =
        chat(prompt, CleanupPrompt.userMessage(transcript), transcript.characterCount)

    /** What Raw types. Only how English words in Nepali letters are spelled is asked for, and by rules when there is no answer in time. */
    public suspend fun asSaid(said: LanguageCommand.Parsed, names: List<String> = emptyList()): String = spelled(said, names) ?: said.asSaid

    /** The same, or null without an answer, for who can ask again. */
    public suspend fun spelled(said: LanguageCommand.Parsed, names: List<String> = emptyList()): String? {
        if (!said.needsSpelling) return said.asSaid
        return try {
            said.asSaid(cleanup(said.text, SpokenNames.told(Prompts.letters, names)))
        } catch (error: DictationError) {
            if (error == DictationError.EmptyResponse) said.asSaid else null // no English word in it
        }
    }

    /**
     * Fixes spelling, grammar and punctuation only (see [ProofreadPrompt]).
     * @throws DictationError
     */
    public suspend fun proofread(text: String): String =
        chat(ProofreadPrompt.SYSTEM, ProofreadPrompt.userMessage(text), text.characterCount)

    /**
     * Rewrites a message, saying the same (see [Rewrite.prompt]). [names] only count for what was said: typed ones are right
     * already.
     * @throws DictationError
     */
    public suspend fun rewrite(
        text: String, rewrite: Rewrite, isSpoken: Boolean = false, script: OutputScript? = null, names: List<String> = emptyList(),
    ): String =
        chat(SpokenNames.told(rewrite.prompt(isSpoken, script), if (isSpoken) names else emptyList()), ProofreadPrompt.userMessage(text), text.characterCount)

    /**
     * Carries out an order (see [SpokenOrder]). [heard]: the whole sentence, with "mic drop", so that an ordinary one can be told
     * from an order. [text]: everything in the box. [saidBefore], [isWhole]: see [SpokenOrder.user].
     * @throws DictationError
     */
    public suspend fun carryOut(
        heard: String, text: String, saidBefore: String = "", isWhole: Boolean = true, writesIn: WritingLanguage? = null, names: List<String> = emptyList(),
    ): SpokenOrder.Result {
        // Something new can be much longer than the order.
        val length = maxOf(SHORTEST_ORDER, heard.characterCount + text.characterCount)
        val question = SpokenOrder.user(heard, text, saidBefore, isWhole)
        val reply = chat(SpokenOrder.system(writesIn, names), question, length, form = SpokenOrder.form(hasText = text.isNotEmpty()))
        val result = SpokenOrder.result(reply, isEmptyBox = text.isEmpty()) ?: throw DictationError.EmptyResponse
        if (SpokenOrder.isEcho(result.text, heard, saidBefore)) return SpokenOrder.Result(SpokenOrder.Place.DICTATION)
        if (EnglishLetters.missing(text) || SpokenOrder.asksForLetters(heard)) return result
        return result.copy(text = EnglishLetters.evened(result.text))
    }

    /** For words that come while they are being said. */
    public fun liveLine(names: List<String> = emptyList()): LiveLine =
        OpenAILiveLine(http, LiveSession.address(baseUrl), names = names, readKey = readKey)

    /**
     * Whether the key works. Reading the list of models works without credit, so this also asks for a word (a tiny part
     * of a cent).
     * @throws DictationError
     */
    public suspend fun validateKey() {
        send(request("models"), KEY_CHECK_TIMEOUT)
        try {
            chat("Reply with OK.", "OK", length = 2, timeout = KEY_CHECK_TIMEOUT)
        } catch (_: DictationError.EmptyResponse) {
            // It answered: the key works.
        }
    }

    /** Opens the connection, so that the first dictation is sent sooner. Sends no key, and doesn't care about the answer. */
    public suspend fun warmUp() {
        try {
            send(Request.Builder().url(baseUrl.resolve("models")!!).head(), KEY_CHECK_TIMEOUT)
        } catch (_: DictationError) {
            // The dictation will say what is wrong.
        }
    }

    /**
     * [length]: characters in the message itself. The reply is about as long, so its limit and the wait grow with it. The
     * limit is twice that: a letter of Punjabi or Kannada can take more than one token, and a translation can be longer.
     */
    private suspend fun chat(
        system: String, user: String, length: Int, timeout: Long = chatTimeout(length), form: SpokenOrder.Form? = null,
    ): String {
        val body = chatBody(cleanupModel, system, user, 2 * length, form).toRequestBody("application/json".toMediaType())
        return reply(send(request("chat/completions").post(body), timeout)) ?: throw DictationError.EmptyResponse
    }

    private fun request(path: String): Request.Builder {
        val key = readKey()?.ifEmpty { null } ?: throw DictationError.MissingKey
        return Request.Builder().url(baseUrl.resolve(path)!!).header("Authorization", "Bearer $key")
    }

    /** [timeout]: seconds without progress before giving up. */
    private suspend fun send(request: Request.Builder, timeout: Long): String {
        val call = http.newBuilder()
            .connectTimeout(timeout, TimeUnit.SECONDS).writeTimeout(timeout, TimeUnit.SECONDS).readTimeout(timeout, TimeUnit.SECONDS)
            .callTimeout(timeout + LEASE_MARGIN, TimeUnit.SECONDS)
            .build().newCall(request.build())
        val result = suspendCancellableCoroutine { waiting ->
            waiting.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) = waiting.resume(Result.failure(failure(e)))

                override fun onResponse(call: Call, response: Response) = waiting.resume(
                    try {
                        val body = response.use { it.body.string() }
                        if (response.isSuccessful) Result.success(body) else Result.failure(refusal(response.code, body))
                    } catch (e: IOException) {
                        Result.failure(failure(e))
                    },
                )
            })
        }
        return result.getOrThrow()
    }

    private fun failure(e: IOException) = if (e is InterruptedIOException) DictationError.Timeout else DictationError.Offline

    internal companion object {
        private const val KEY_CHECK_TIMEOUT = 10L

        /** In characters. */
        private const val SHORTEST_ORDER = 1500

        /** How long uploading may take on top of waiting for the answer, in seconds. */
        const val LEASE_MARGIN = 30L

        /** Seconds to wait for a transcript: 15, and 1 more for every 5 s of speech (about 8 KB a second). */
        fun transcriptionTimeout(audioBytes: Long): Long = 15 + audioBytes / 40_000

        /** Seconds to wait for a message of [length] characters. The reply is about as long. */
        fun chatTimeout(length: Int): Long = 8L + length / 250

        /** See developers.openai.com/api/docs/guides/error-codes. */
        fun refusal(status: Int, body: String): DictationError {
            val error = decode<Refusal>(body)?.error
            val code = error?.code ?: error?.type ?: ""
            return when {
                status == 401 -> DictationError.InvalidKey
                status == 429 && code.endsWith("spend_limit_exceeded") -> DictationError.SpendLimit
                status == 429 && (error?.type == "insufficient_quota" || code == "insufficient_quota" ||
                    code == "credit_balance_exhausted" || code.startsWith("billing_")) -> DictationError.NoCredit
                status == 429 || status == 503 -> DictationError.Busy
                status == 403 && code.startsWith("unsupported_country") -> DictationError.UnsupportedPlace
                status == 403 || status == 404 -> DictationError.NotAllowed
                else -> DictationError.Server(status)
            }
        }

        fun chatBody(model: String, system: String, user: String, length: Int, form: SpokenOrder.Form? = null): String = json.encodeToString(
            ChatRequest(model, listOf(Message("system", system), Message("user", user)), maxCompletionTokens = maxOf(400, length), responseFormat = form),
        )

        /** Null when there is none, or when it was cut off: a whole text is never replaced with part of one. */
        fun reply(body: String): String? {
            val choice = decode<ChatResponse>(body)?.choices?.firstOrNull() ?: return null
            return if (choice.finishReason == "length") null else choice.message.content?.trimmed()
        }

        private val json = Json {
            ignoreUnknownKeys = true
            encodeDefaults = true
            explicitNulls = false
        }

        private inline fun <reified T> decode(body: String): T? = try {
            json.decodeFromString<T>(body)
        } catch (_: SerializationException) {
            null
        }
    }

    @Serializable
    private class Transcription(val text: String)

    @Serializable
    private class Message(val role: String, val content: String?)

    @Serializable
    private class ChatRequest(
        val model: String,
        val messages: List<Message>,
        @SerialName("reasoning_effort") val reasoningEffort: String = "none",
        val verbosity: String = "low",
        val store: Boolean = false,
        @SerialName("max_completion_tokens") val maxCompletionTokens: Int,
        @SerialName("response_format") val responseFormat: SpokenOrder.Form? = null,
    )

    @Serializable
    private class ChatResponse(val choices: List<Choice>)

    @Serializable
    private class Choice(val message: Reply, @SerialName("finish_reason") val finishReason: String? = null)

    @Serializable
    private class Reply(val content: String? = null)

    @Serializable
    private class Refusal(val error: Details)

    @Serializable
    private class Details(val type: String? = null, val code: String? = null)
}
