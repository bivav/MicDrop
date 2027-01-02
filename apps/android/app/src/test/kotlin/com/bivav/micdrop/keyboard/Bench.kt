package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.HistoryStore
import com.bivav.micdrop.core.LearnedWordsStore
import com.bivav.micdrop.core.LiveLine
import com.bivav.micdrop.core.OpenAIClient
import com.bivav.micdrop.core.SettingsStore
import com.bivav.micdrop.core.SwipeWords
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.file.Files
import java.util.concurrent.AbstractExecutorService
import java.util.concurrent.TimeUnit
import kotlin.test.assertEquals
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import okhttp3.Dispatcher
import okhttp3.Interceptor
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody

/** A text box in a pretend app. [told] hears where the cursor went, a little later, as from Android. */
class PretendBox(var text: String = "", var start: Int = text.length, var end: Int = start) : Connection {
    var told: (oldStart: Int, start: Int, end: Int) -> Unit = { _, _, _ -> }

    /** The app doesn't say what is in the box. */
    var isSilent = false

    /** Older versions of Android say where the cursor went in the middle of an edit, when the box is in MicDrop itself. */
    var tellsAtOnce = false

    /** What the app makes of typed text. */
    var changes: (String) -> String = { it }
    var returns = 0
    var reads = 0

    override fun before(units: Int): String? = if (isSilent) null else text.take(minOf(start, end)).takeLast(units).also { reads++ }
    override fun after(units: Int): String? = if (isSilent) null else text.drop(maxOf(start, end)).take(units).also { reads++ }

    override fun selected(): String? = if (isSilent) null else text.substring(minOf(start, end), maxOf(start, end)).also { reads++ }

    override fun insert(text: String) = put(changes(text), minOf(start, end), maxOf(start, end))
    override fun delete(before: Int, after: Int) {
        val cursor = start
        text = text.removeRange(cursor, minOf(text.length, cursor + after))
        put("", maxOf(0, cursor - before), cursor)
    }

    override fun pressDelete() = if (start != end) put("", minOf(start, end), maxOf(start, end)) else put("", maxOf(0, start - 1), start)
    override fun pressReturn() {
        returns++
    }

    override fun together(edits: () -> Unit) = edits()

    private fun put(new: String, from: Int, to: Int) {
        text = text.replaceRange(from, to, new)
        select(from + new.length)
    }

    fun select(start: Int, end: Int = start) {
        val old = this.start
        this.start = start
        this.end = end
        told(old, start, end)
    }

    /** The app empties the box, as chats do after sending. */
    fun send() {
        text = ""
        select(0)
    }
}

class PretendRecorder(private val uptime: () -> Long) : Recorder {
    override fun mimeType(isLive: Boolean) = if (isLive) "audio/wav" else "audio/ogg"
    var wasLive = false
    var fails = false

    /** Until it completes, the microphone doesn't start. */
    var starts: CompletableDeferred<Unit>? = null
    var isRecording = false
    var recordings = 0
    var takeAway: () -> Unit = {}

    /** How loud it is, 0 to 1. */
    var loudness = 0.2f

    override suspend fun start(file: File, onSound: ((ByteArray) -> Unit)?, onStopped: () -> Unit): Recording {
        starts?.await()
        if (fails) throw IOException("No microphone")
        check(!isRecording) { "Two recordings at once" }
        isRecording = true
        recordings++
        wasLive = onSound != null
        takeAway = onStopped
        val began = uptime()
        file.writeBytes(ByteArray(0))
        return object : Recording {
            override suspend fun level() = loudness
            override suspend fun stop() {
                isRecording = false
                onSound?.invoke(ByteArray(100))
                file.writeBytes(ByteArray(((uptime() - began) * 4).toInt()))
            }
        }
    }
}

/** OpenAI hears while someone speaks. */
class PretendLine : LiveLine {
    private var onText: (String) -> Unit = {}
    private var all = ""
    var end = LiveLine.Heard("", isWhole = false)
    var opened = 0
    var closed = 0
    var sounds = 0

    /** [more] was heard. */
    fun say(more: String) {
        all += more
        onText(all)
    }

    override fun open(onText: (String) -> Unit) {
        opened++
        this.onText = onText
    }

    override fun add(sound: ByteArray) {
        sounds++
    }

    override suspend fun finish() = end
    override fun close() {
        closed++
    }
}

/** What was copied, in any app. */
class PretendClipboard : PhoneClipboard {
    var copied: String? = null
    var isSecret = false
    private var copies = 0
    var reads = 0
    override val marker: String? get() = if (copies == 0) null else "$copies"
    override fun text(): String? = copied.takeIf { !isSecret }.also { reads++ }

    fun put(text: String?, secret: Boolean = false) {
        copied = text
        isSecret = secret
        copies++
    }
}

/** Everything a keyboard needs, pretended, with time that passes at once. */
@OptIn(ExperimentalCoroutinesApi::class)
class Bench(val scope: TestScope, box: PretendBox, kind: BoxKind, val folder: File, opensOnMic: Boolean = false) {
    private val dispatcher = StandardTestDispatcher(scope.testScheduler)
    val uptime: () -> Long = { scope.testScheduler.currentTime + 1_000_000 }
    val recorder = PretendRecorder(uptime)
    val clipboard = PretendClipboard()
    val line = PretendLine()

    /** What the line was told to listen for. */
    var lineNames = emptyList<String>()
    private val began = System.currentTimeMillis()
    var key: String? = "sk-test"
    var hasMicrophone = true

    /** The phone's personal dictionary. */
    var shortcuts = emptyList<Shortcut>()

    /** What OpenAI hears and answers. */
    var transcript = "so um hello there"
    var answer: (String) -> String = { "Hello there." }
    var status = 200
    var offline = false
    val asked = mutableListOf<String>()

    /** What it was asked to write, as it was sent. */
    val sent = mutableListOf<String>()

    /** What OpenAI answers next, one after the other. */
    fun answers(vararg texts: String) {
        val left = ArrayDeque(texts.toList())
        answer = { left.removeFirst() }
    }

    private var current: PretendBox? = null

    /** Happens while OpenAI is working on it. */
    var meanwhile: () -> Unit = {}

    private val openAI = Interceptor { chain ->
        val path = chain.request().url.encodedPath
        val isWarmUp = path.endsWith("/models")
        if (!isWarmUp) {
            asked += path.substringAfterLast('/')
            meanwhile().also { meanwhile = {} }
            if (offline) throw IOException("No connection")
        }
        val body = when {
            path.endsWith("transcriptions") -> """{"text":"$transcript"}"""
            path.endsWith("completions") -> {
                val sent = okio.Buffer().also { chain.request().body!!.writeTo(it) }.readUtf8()
                this.sent += sent
                """{"choices":[{"message":{"content":"${answer(sent)}"}}]}"""
            }
            else -> "{}"
        }
        Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(status).message("").body(body.toResponseBody()).build()
    }
    private val feedback = object : Feedback {
        override fun key() = Unit
        override fun button() = Unit
        override fun thud(isFirst: Boolean) = Unit
    }
    val controller = KeyboardController(
        Phone(
            folder, recorder, feedback,
            OpenAIClient(OkHttpClient.Builder().dispatcher(Dispatcher(AtOnce)).addInterceptor(openAI).build()) { key },
            list, hasKey = { key != null }, hasMicrophone = { hasMicrophone }, uptime,
            clipboard, liveLine = { names -> line.also { lineNames = names } }, shortcuts = { shortcuts }, now = { began + scope.testScheduler.currentTime },
        ),
        scope.backgroundScope, dispatcher, dispatcher,
    )
    val typing get() = controller.typing
    val shown get() = controller.state.status.value
    val mic get() = shown.mic
    val screen get() = controller.state.screen.value
    val suggestions get() = controller.state.suggestions.value
    val copied get() = controller.state.copied.value
    val draft get() = controller.state.draft.value
    val history get() = HistoryStore(File(folder, KeyboardController.HISTORY_FOLDER))
    val learned get() = LearnedWordsStore(folder).load()

    init {
        // Most tests are about the keys. Those of `OpensOnMicTest` ask for the mic, as it is to begin with.
        SettingsStore(folder).update { it.copy(opensOnMic = opensOnMic) }
        go(box, kind)
        controller.opened()
        scope.runCurrent()
    }

    /** The user taps another box. */
    fun go(box: PretendBox, kind: BoxKind = BoxKind()) {
        controller.closeBox()
        watch(box)
        controller.openBox(box, kind, isSame = false, box.start, box.end)
    }

    /** Android starts the keyboard afresh without leaving. The app did that to its box, or [box] is another one on the same web page. */
    fun restart(box: PretendBox, kind: BoxKind = BoxKind()) {
        watch(box)
        controller.openBox(box, kind, isSame = true, box.start, box.end)
        controller.opened()
    }

    private fun watch(box: PretendBox) {
        box.told = told@{ oldStart, start, end ->
            if (box.tellsAtOnce) return@told controller.cursorMoved(oldStart, start, end)
            scope.backgroundScope.launch {
                delay(20)
                if (box === current) controller.cursorMoved(oldStart, start, end)
            }
        }
        current = box
    }

    fun type(text: String) {
        for (c in text) {
            if (c == ' ') typing.space() else typing.type(c.toString())
            pass(150)
        }
    }

    fun settings(change: (AppSettings) -> AppSettings) {
        SettingsStore(folder).update(change)
        controller.opened()
        pass(1)
    }

    /** An app copies [text]. Null: a picture. */
    fun copy(text: String?, secret: Boolean = false) {
        clipboard.put(text, secret)
        controller.clips.noticed()
        pass(10)
    }

    fun pass(milliseconds: Long) {
        scope.advanceTimeBy(milliseconds)
        scope.runCurrent()
    }

    /** Taps the mic, talks and taps ✓. */
    fun dictate(raw: Boolean = false, seconds: Int = 3) {
        if (raw) controller.dictation.holdMic() else controller.dictation.tapMic()
        pass(1000L * seconds)
        controller.dictation.tapMic()
        pass(10)
    }

    companion object {
        val list: SwipeWords = SwipeWords.read(ByteBuffer.wrap(File("../../../shared/data/swipe-words.bin").readBytes()))!!
    }
}

fun bench(
    text: String = "", kind: BoxKind = BoxKind(), folder: File = Files.createTempDirectory("micdrop").toFile(), opensOnMic: Boolean = false,
    test: Bench.(PretendBox) -> Unit,
) =
    runTest {
        val box = PretendBox(text)
        try {
            Bench(this, box, kind, folder, opensOnMic).test(box)
        } finally {
            folder.deleteRecursively()
        }
    }

fun Bench.assertText(expected: String, box: PretendBox) {
    pass(400)
    assertEquals(expected, box.text)
}

/** Runs work right where it is asked for. */
private object AtOnce : AbstractExecutorService() {
    override fun execute(command: Runnable) = command.run()
    override fun shutdown() = Unit
    override fun shutdownNow() = emptyList<Runnable>()
    override fun isShutdown() = false
    override fun isTerminated() = false
    override fun awaitTermination(timeout: Long, unit: TimeUnit) = true
}
