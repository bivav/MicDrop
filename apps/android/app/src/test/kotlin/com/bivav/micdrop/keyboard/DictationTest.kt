package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.CleanupLevel
import com.bivav.micdrop.core.DictationRecord.Status
import com.bivav.micdrop.core.generated.Strings
import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred

class DictationTest {
    @Test fun `tap, talk, tap`() = bench("Hey.") { box ->
        val before = shown
        controller.dictation.tapMic()
        assertEquals(Screen.VOICE, screen)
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
        assertEquals(Style.BALANCED, shown.restyle?.selected)
        assertEquals(Screen.VOICE, screen)
        controller.dictation.closeVoice()
        assertEquals(Screen.KEYS, screen)
    }

    /** -60 dB is a quiet room and -42 a soft voice, which a fixed limit took for silence. */
    @Test fun `the wave follows a soft voice and rests while nobody speaks`() = bench {
        fun voice() = WaveView.strength(controller.state.levels.value)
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
        controller.dictation.closeVoice()
        recorder.starts!!.complete(Unit)
        pass(10)
        assertFalse(recorder.isRecording)

        controller.dictation.tapMic()
        pass(3000)
        controller.dictation.closeVoice()
        pass(10)
        assertFalse(recorder.isRecording)

        meanwhile = { controller.dictation.closeVoice() }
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

    // Styles

    @Test fun `another style replaces the text, and going back asks nothing`() = bench("Hey.") { box ->
        dictate()
        answer = { "Hi." }
        controller.dictation.restyle(Style.POLISHED)
        assertText("Hey. Hi.", box)
        asked.clear()
        controller.dictation.restyle(Style.BALANCED)
        assertText("Hey. Hello there.", box)
        controller.dictation.restyle(Style.RAW)
        assertText("Hey. so um hello there", box)
        assertTrue(asked.isEmpty())
    }

    @Test fun `styles go away once the text changes or time passes`() = bench { box ->
        dictate()
        controller.typing.type("x")
        assertNull(shown.restyle)
        dictate()
        box.select(0)
        pass(50)
        assertNull(shown.restyle)
        box.select(box.text.length)
        pass(50)
        dictate()
        pass(29_000)
        assertTrue(shown.restyle != null)
        pass(2000)
        assertNull(shown.restyle)
    }

    @Test fun `text changed while another style is written stays as the user left it`() = bench { box ->
        dictate()
        meanwhile = { box.text = "Something else"; box.select(3) }
        controller.dictation.restyle(Style.LIGHT)
        assertText("Something else", box)
    }

    @Test fun `dictated words are learned once settled`() = bench { _ ->
        answer = { "Timi kasto chau" }
        dictate()
        pass(31_000)
        assertEquals(3, learned.count)
    }

    @Test fun `the level can change until the end`() = bench { _ ->
        controller.dictation.tapMic()
        pass(2000)
        controller.nextLevel()
        assertEquals(CleanupLevel.POLISHED, shown.level)
        controller.dictation.tapMic()
        pass(10)
        assertEquals(Style.POLISHED, shown.restyle?.selected)
    }

    // Fix

    @Test fun `fix and undo`() = bench("helo ther my freind") { box ->
        answer = { "Hello there, my friend." }
        assertTrue(shown.canFix)
        controller.fix()
        pass(10)
        assertText("Hello there, my friend.", box)
        assertTrue(shown.fix is Fix.Undo)
        controller.undoFix()
        assertText("helo ther my freind", box)
        assertNull(shown.fix)
        assertTrue(shown.canFix)
    }

    @Test fun `fix works on the whole message with the cursor in the middle`() = bench("helo ther my freind ok") { box ->
        box.select(10)
        pass(50)
        answer = { "Hello there my friend ok" }
        controller.fix()
        pass(10)
        assertText("Hello there my friend ok", box)
        controller.undoFix()
        assertText("helo ther my freind ok", box)
    }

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
        assertNull(shown.fix)
        controller.fix()
        pass(10)
        assertTrue(shown.fix is Fix.Undo)
        typing.space()
        assertNull(shown.fix)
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

    @Test fun `restyles in MicDrop's own boxes`() = bench { box ->
        box.tellsAtOnce = true
        dictate()
        controller.dictation.restyle(Style.RAW) // before the keyboard compares its copy with the app
        pass(10)
        assertEquals("so um hello there", box.text)
        repeat(2) { typing.backspace() }
        assertText("so um hello the", box)
    }
}
