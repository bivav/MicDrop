package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.DictationRecord.Status
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred

class DictationTest {
    @Test fun `tap, talk, tap`() = bench("Hey.") { box ->
        val before = shown
        controller.dictation.tapMic()
        assertEquals(Screen.KEYS, screen) // they stay
        assertEquals(before.copy(isStarting = true), shown) // nothing says it listens before it does
        pass(1)
        assertTrue(recorder.isRecording) // from the first moment
        assertEquals(before.copy(mic = Mic.Recording(0, isRaw = false)), shown)
        pass(2500)
        assertEquals(Mic.Recording(2, isRaw = false), mic)
        controller.dictation.tapMic()
        pass(10)
        assertFalse(recorder.isRecording)
        assertText("Hey. Hello there.", box)
        assertEquals(listOf("transcriptions", "completions"), asked)
        assertEquals(Status.DONE, history.all().single().status)
        assertEquals(WritingStyle.BALANCED, shown.row?.way)
    }

    /** -60 dB is a quiet room and -42 a soft voice, which a fixed limit took for silence. */
    @Test fun `the wave follows a soft voice and rests while nobody speaks`() = bench {
        fun voice() = controller.state.voice
        recorder.loudness = 0f // before the microphone gives anything
        controller.dictation.tapMic()
        pass(100)
        recorder.loudness = 0.001f
        pass(1500)
        assertEquals(0f, voice())
        recorder.loudness = 0.008f
        pass(500)
        assertTrue(voice() > 0.6f, "${voice()}")
        recorder.loudness = 0.001f
        pass(500)
        assertEquals(0f, voice())
    }

    @Test fun `the keys work while it listens`() = bench { box ->
        controller.dictation.tapMic()
        pass(1000)
        type("see")
        assertTrue(recorder.isRecording)
        controller.dictation.tapMic()
        assertText("See Hello there.", box)
        assertEquals(WritingStyle.BALANCED, shown.row?.way)
    }

    @Test fun `a delete key that is held stops when the message comes`() = bench("one two three") { box ->
        meanwhile = typing::startDeleting // the keys work while it writes
        dictate()
        pass(3000)
        assertText("one two thre Hello there.", box)
    }

    @Test fun `from the clipboard it goes back to the keys, and emoji search waits`() = bench {
        settings { it.copy(keepsClipboard = true) }
        controller.clips.show()
        assertEquals(Screen.CLIPBOARD, screen)
        controller.dictation.tapMic()
        assertEquals(Screen.KEYS, screen)
        pass(1000)
        controller.showEmoji()
        assertFalse(controller.state.offersSearch)
        controller.dictation.tapMic()
        pass(10)
        assertTrue(controller.state.offersSearch)
    }

    @Test fun `a double tap on the mic doesn't finish`() = bench { box ->
        controller.dictation.tapMic()
        pass(100)
        controller.dictation.tapMic()
        pass(399)
        controller.dictation.tapMic()
        pass(1)
        assertTrue(recorder.isRecording)
        controller.dictation.tapMic() // half a second after the first one
        assertText("Hello there.", box)
        assertEquals(1, recorder.recordings)
    }

    @Test fun `a double tap that is handled late doesn't finish either`() = bench { box ->
        val touched = uptime()
        pass(300) // the phone is busy
        controller.dictation.tapMic(touched)
        pass(700)
        controller.dictation.tapMic(touched + 499)
        pass(100)
        assertTrue(recorder.isRecording)
        controller.dictation.tapMic(touched + 500)
        assertText("Hello there.", box)
        assertEquals(0.8, history.all().single().seconds) // since it listens, not since the touch
    }

    @Test fun `a double tap whose second press is held doesn't finish either`() = bench { box ->
        controller.dictation.tapMic()
        pass(300) // the finger is down again
        pass(Design.Time.holdForRaw)
        controller.dictation.holdMic()
        pass(200)
        assertTrue(recorder.isRecording)
        controller.dictation.holdMic() // down half a second after the first one
        assertText("Hello there.", box)
        assertEquals(1, recorder.recordings)
    }

    @Test fun `every dictation has its own double tap`() = bench { box ->
        dictate()
        controller.dictation.tapMic()
        pass(200)
        controller.dictation.tapMic()
        pass(2000)
        assertTrue(recorder.isRecording)
        controller.dictation.tapMic()
        assertText("Hello there. Hello there.", box)
    }

    @Test fun `holding the mic types what was said`() = bench { box ->
        dictate(raw = true)
        assertText("so um hello there", box)
        assertEquals(listOf("transcriptions"), asked)
    }

    @Test fun `holding is raw from the start, and a tap or another hold finishes`() = bench { box ->
        controller.dictation.holdMic()
        pass(100)
        assertEquals(Mic.Recording(0, isRaw = true), mic)
        controller.dictation.tapMic() // too soon
        pass(1900)
        assertEquals(Mic.Recording(2, isRaw = true), mic)
        controller.dictation.holdMic()
        assertText("so um hello there", box)
        assertEquals(listOf("transcriptions"), asked)
    }

    @Test fun `with a slow microphone, it doesn't look as if it listens and can't be finished`() = bench { box ->
        val before = shown
        recorder.starts = CompletableDeferred()
        controller.dictation.tapMic()
        pass(5000)
        controller.dictation.tapMic()
        controller.dictation.holdMic()
        pass(1000)
        assertEquals(before.copy(isStarting = true), shown)
        recorder.starts!!.complete(Unit)
        pass(10)
        assertEquals(before.copy(mic = Mic.Recording(0, isRaw = false)), shown) // the time starts now
        pass(1000)
        controller.dictation.tapMic()
        assertText("Hello there.", box)
    }

    @Test fun `too short, or nothing said, types nothing and costs nothing`() = bench { box ->
        controller.dictation.tapMic()
        pass(100)
        recorder.takeAway()
        pass(10)
        assertEquals(Mic.Message(Strings.Message.microphoneStopped), mic)
        assertText("", box)
        assertTrue(asked.isEmpty())
        assertTrue(history.all().isEmpty())
    }

    @Test fun `cancelling while starting, listening or writing leaves nothing behind`() = bench { box ->
        recorder.starts = CompletableDeferred()
        controller.dictation.tapMic()
        pass(100)
        controller.dictation.cancel()
        recorder.starts!!.complete(Unit)
        pass(10)
        assertFalse(recorder.isRecording)

        controller.dictation.tapMic()
        pass(3000)
        controller.dictation.cancel()
        pass(10)
        assertFalse(recorder.isRecording)

        meanwhile = { controller.dictation.cancel() }
        dictate()
        assertEquals(Mic.Idle, mic)
        assertText("", box)
        assertTrue(history.all().isEmpty())
        assertTrue(File(folder, "history/audio").listFiles().orEmpty().isEmpty())

        dictate() // and it still works
        assertText("Hello there.", box)
    }

    @Test fun `never typed into another box`() = bench { box ->
        val other = PretendBox()
        meanwhile = { go(other) }
        dictate()
        assertEquals(Mic.Message(Strings.Message.savedToHistory), mic)
        assertText("", box)
        assertText("", other)
        assertEquals("Hello there.", history.all().single().cleaned)
    }

    /** Older versions of Android then say that the keyboard came up, though it never went away. */
    @Test fun `a tap in the same box changes nothing`() = bench { box ->
        controller.dictation.tapMic()
        pass(1000)
        controller.opened()
        pass(1000)
        meanwhile = { controller.opened() }
        controller.dictation.tapMic()
        assertText("Hello there.", box)
    }

    /** Android calls it the same box, and only says that it starts afresh. */
    @Test fun `never typed into another box of the same web page`() {
        for (whileTalking in listOf(true, false)) for (kind in listOf(BoxKind(), password)) bench { box ->
            val other = PretendBox()
            controller.dictation.tapMic()
            pass(1000)
            if (whileTalking) restart(other, kind) else meanwhile = { restart(other, kind) }
            pass(1000)
            controller.dictation.tapMic()
            pass(10)
            assertEquals(Mic.Message(Strings.Message.savedToHistory), mic)
            assertText("", box)
            assertText("", other)
            assertEquals("Hello there.", history.all().single().cleaned)
        }
    }

    @Test fun `no mic in a password box, also when a dictation ends there`() = bench { _ ->
        val other = PretendBox()
        meanwhile = { go(other, password) }
        dictate()
        assertEquals(Mic.Message(Strings.Message.savedToHistory), mic)
        controller.dictation.tapMic()
        pass(1000)
        assertEquals(1, recorder.recordings)
        assertEquals(Mic.NeedsSetup(Strings.Message.privateBox), mic)
        go(PretendBox())
        assertEquals(Mic.Idle, mic)
    }

    @Test fun `no mic in a password box, also when a message goes away there`() {
        val ends = listOf<Bench.() -> Unit>(
            { dictate() },
            { offline = true; dictate() },
            { controller.fix() },
            { controller.closeBox(); controller.dictation.tapMic(); pass(2000); controller.dictation.cancel() },
        )
        for (end in ends) bench("helo ther my freind") { _ ->
            pass(1000)
            meanwhile = { go(PretendBox(), password) }
            end()
            go(PretendBox(), password)
            pass(6000)
            assertEquals(Mic.NeedsSetup(Strings.Message.privateBox), mic)
        }
    }

    private val password = BoxKind(holdsWriting = false, suggests = false, isPassword = true, capitalizes = false)

    @Test fun `closing the keyboard keeps what was said, in History`() = bench { box ->
        controller.dictation.tapMic()
        pass(3000)
        controller.closed()
        pass(10)
        assertFalse(recorder.isRecording)
        assertText("", box)
        assertEquals("Hello there.", history.all().single().cleaned)
        controller.opened()
        assertEquals(Screen.KEYS, screen)
        assertText("", box)
    }

    @Test fun `closed while it writes, the keyboard says what came of it when it opens again`() = bench { box ->
        val ends = listOf<Pair<String, Bench.() -> Unit>>(
            Strings.Message.savedToHistory to {},
            Strings.Message.offlineSaved to { offline = true },
            Strings.Message.nothingHeard to { transcript = "" },
        )
        for ((text, end) in ends) {
            end()
            meanwhile = { controller.closed() }
            dictate()
            assertEquals(Mic.Idle, mic)
            pass(60_000)
            offline = false
            controller.opened()
            assertEquals(Mic.Message(text), mic)
            pass(5000)
            assertEquals(Mic.Idle, mic)
            controller.closed()
            controller.opened()
            assertEquals(Mic.Idle, mic, "It is said once")
            assertText("", box)
        }
    }

    @Test fun `closed and opened again while it writes, it says so when it is done`() = bench { box ->
        meanwhile = {
            controller.closed()
            controller.opened()
        }
        dictate()
        assertEquals(Mic.Message(Strings.Message.savedToHistory), mic)
        assertText("", box)
    }

    @Test fun `with History off, nothing is kept when nothing was heard and the keyboard was closed`() = bench { _ ->
        settings { it.copy(keepsHistory = false) }
        transcript = ""
        meanwhile = { controller.closed() }
        dictate()
        assertEquals(emptyList(), history.all())
    }

    @Test fun `when the microphone is taken away, what was said is typed, and it says so`() = bench { box ->
        controller.dictation.tapMic()
        pass(3000)
        recorder.takeAway()
        pass(10)
        assertEquals(Mic.Message(Strings.Message.microphoneStoppedEarly), mic)
        assertText("Hello there.", box)
    }

    @Test fun `it stops by itself at the longest length`() = bench { box ->
        settings { it.copy(maxRecordingSeconds = 30) }
        controller.dictation.tapMic()
        pass(29_900)
        assertTrue(recorder.isRecording)
        pass(200)
        assertText("Hello there.", box)
    }

    @Test fun `no connection keeps it for later, and it is finished next time`() = bench { box ->
        offline = true
        dictate()
        assertEquals(Mic.Message(Strings.Message.offlineSaved), mic)
        assertText("", box)
        assertEquals(Status.TRANSCRIBE_FAILED, history.all().single().status)
        assertTrue(history.audioFile(history.all().single().id).length() > 0)
    }

    @Test fun `a recording cut off by a crash is finished on the next opening`() {
        val folder = Files.createTempDirectory("micdrop").toFile()
        val history = com.bivav.micdrop.core.HistoryStore(File(folder, KeyboardController.HISTORY_FOLDER))
        val record = history.begin("audio/ogg", false, System.currentTimeMillis())
        history.audioFile(record.id).apply { writeBytes(ByteArray(9000)); setLastModified(System.currentTimeMillis() - 60_000) }
        bench(folder = folder) { box ->
            pass(100)
            assertEquals("Hello there.", history.all().single().cleaned)
            assertText("", box)
        }
    }

    @Test fun `without a key, the microphone or its permission`() = bench { _ ->
        key = null
        controller.opened()
        assertEquals(Mic.NeedsSetup(Strings.Message.addKey), mic)
        controller.dictation.tapMic()
        assertEquals(Screen.KEYS, screen)
        key = "sk-test"
        hasMicrophone = false
        controller.opened()
        assertEquals(Mic.NeedsSetup(Strings.Message.allowMicrophone), mic)
        hasMicrophone = true
        controller.opened()
        assertEquals(Mic.Idle, mic)
        recorder.fails = true
        controller.dictation.tapMic()
        pass(10)
        assertEquals(Mic.Message(Strings.Message.microphoneUnavailable), mic)
        assertTrue(history.all().isEmpty())
    }

    // Fix

    @Test fun `what changed meanwhile is left alone`() = bench("helo") { box ->
        answer = { "Hello" }
        meanwhile = { box.text = "helo you"; box.select(8) }
        controller.fix()
        pass(10)
        assertEquals(Mic.Message(Strings.Message.changedCannotFix), mic)
        assertText("helo you", box)
    }

    @Test fun `typing drops a fix under way, and undo`() = bench("helo") { box ->
        answer = { "Hello" }
        meanwhile = { controller.typing.type("x") }
        controller.fix()
        assertText("helox", box)
        assertFalse(shown.isFixing)
        assertTrue(shown.canFix)
    }

    @Test fun `an answer that isn't a correction is refused`() = bench("helo") { box ->
        answer = { "Sure! Here is a long essay about greetings, their history, and why people say them to one another." }
        controller.fix()
        pass(10)
        assertEquals(Mic.Message(Strings.Message.cannotFix), mic)
        assertText("helo", box)
    }

    @Test fun `pictures in the text are never deleted`() = bench("a\uFFFChelo") { box ->
        answer = { "Hello" }
        controller.fix()
        pass(10)
        assertText("a\uFFFCHello", box)
    }

    // History off

    private fun Bench.files() = File(folder, KeyboardController.HISTORY_FOLDER).walk().filter { it.isFile && it.extension != "json" }.toList()

    @Test fun `with History off, nothing of a dictation is kept`() = bench("Hey.") { box ->
        dictate()
        settings { it.copy(keepsHistory = false) }
        dictate()
        assertText("Hey. Hello there. Hello there.", box)
        assertEquals(1, history.all().size) // what was kept before stays
        assertEquals(emptyList(), files())
        controller.styles.choose(WritingStyle.RAW) // the row has what it needs
        assertText("Hey. Hello there. so um hello there", box)
        transcript = ""
        dictate()
        assertEquals(1, history.all().size)
    }

    @Test fun `with History off, what couldn't be typed waits there`() = bench { box ->
        settings { it.copy(keepsHistory = false) }
        offline = true
        dictate()
        assertEquals(Status.TRANSCRIBE_FAILED, history.all().single().status)
        assertEquals(1, files().size)
        offline = false
        meanwhile = { go(PretendBox()) }
        dictate()
        assertEquals("", box.text)
        assertEquals("Hello there.", history.all().first { it.status == Status.DONE }.cleaned)
    }
}
