package com.bivav.micdrop

import android.app.Application
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.PersistableBundle
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.runner.AndroidJUnitRunner
import com.bivav.micdrop.core.ClipboardStore
import com.bivav.micdrop.core.MadeSounds
import com.bivav.micdrop.core.OpenAIClient
import com.bivav.micdrop.keyboard.Recorder
import java.io.File
import java.io.IOException
import java.util.concurrent.CopyOnWriteArrayList
import okhttp3.Interceptor
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import okio.ByteString.Companion.encodeUtf8

/** Runs the tests on the real app, with only OpenAI pretended. */
class PretendRunner : AndroidJUnitRunner() {
    override fun newApplication(loader: ClassLoader, name: String, context: Context): Application =
        super.newApplication(loader, PretendApplication::class.java.name, context)
}

class PretendApplication : MicDropApplication() {
    /** Not the folder and key of someone who also uses this build. */
    override val directory: File get() = File(noBackupFilesDir, "test").apply { mkdirs() }
    override val kept: File get() = directory
    override val vault by lazy { KeyVault(directory, "test-key") }
    override val contactNames by lazy { PretendContacts(this) }
    override fun recorder(keyboard: Context) = PretendMicrophone(super.recorder(keyboard))
    override val client by lazy { OpenAIClient(OkHttpClient.Builder().addInterceptor(PretendOpenAI).build()) { vault.read() } }
}

/** The phone's own microphone, but what the keyboard hears while it only listens is made up. */
class PretendMicrophone(private val real: Recorder) : Recorder by real {
    override suspend fun listen(onSound: (ByteArray) -> Unit, onStopped: () -> Unit) = real.listen({ sound ->
        onSound(ByteArray(sound.size) { synchronized(Room) { Room.sound.removeFirstOrNull() } ?: quiet(it) })
    }, onStopped)

    /** A room is never quite silent. */
    private fun quiet(at: Int): Byte = if (at % 2 == 0) (at * 37 % 7).toByte() else 0
}

/** What there is to hear, as the bytes of a microphone: one thing after the other, and then nothing any more. */
object Room {
    val sound = ArrayDeque<Byte>()

    fun play(made: DoubleArray) = synchronized(this) { MadeSounds.bytes(made).forEach(sound::addLast) }
    fun reset() = synchronized(this) { sound.clear() }
}

/** The contacts of nobody. Android can't take a permission back while the tests run, so whether it is allowed is pretended. */
class PretendContacts(app: Application) : ContactNames(app, app.getSharedPreferences("test-contacts", Context.MODE_PRIVATE)) {
    override var isAllowed = false
    var names = emptyList<String>()

    override fun read() = names

    fun reset() {
        isAllowed = false
        names = emptyList()
        turn(false) // forgets them
        turn(true)
        wasOffered = true
    }
}

val contacts get() = app.contactNames as PretendContacts

/** Answers every request on the phone. None leaves it. */
object PretendOpenAI : Interceptor {
    @Volatile var transcript = "so um hello there"
    @Volatile var answer = "Hello there."
    @Volatile var isOffline = false

    /** How long it thinks. */
    @Volatile var takes = 0L

    /** What the recordings sent to it begin with. */
    val recordings = CopyOnWriteArrayList<String>()

    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
        val path = request.url.encodedPath
        check(request.header("Authorization") == "Bearer $KEY" || path.endsWith("/models")) { "Wrong key" }
        if (isOffline) throw IOException("No connection")
        Thread.sleep(takes)
        val body = when {
            path.endsWith("transcriptions") -> {
                val sent = Buffer().also { request.body!!.writeTo(it) }
                recordings += listOf("OggS", "RIFF").find { sent.indexOf(it.encodeUtf8()) >= 0 } ?: "?"
                """{"text":"$transcript"}"""
            }
            path.endsWith("completions") -> """{"choices":[{"message":{"content":"$answer"}}]}"""
            else -> "{}"
        }
        return Response.Builder().request(request).protocol(Protocol.HTTP_1_1).code(200).message("").body(body.toResponseBody()).build()
    }

    fun reset() {
        transcript = "so um hello there"
        answer = "Hello there."
        isOffline = false
        takes = 0
        recordings.clear()
    }

    /** Looks like a key and is none. */
    const val KEY = "sk-test-000000000000000000000000000000000000"
}

/** Copies [text] in MicDrop, as someone else's app would. */
fun copy(text: String, isSecret: Boolean = false) {
    val clip = ClipData.newPlainText("", text)
    if (isSecret) clip.description.extras = PersistableBundle().apply { putBoolean("android.content.extra.IS_SENSITIVE", true) }
    InstrumentationRegistry.getInstrumentation().runOnMainSync { app.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip) }
}

val keptCopies get() = ClipboardStore(app.directory).list(System.currentTimeMillis())

val app get() = InstrumentationRegistry.getInstrumentation().targetContext.applicationContext as MicDropApplication
