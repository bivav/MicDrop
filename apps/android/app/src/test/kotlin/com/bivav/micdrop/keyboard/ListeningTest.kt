package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.DictationRecord.Status
import com.bivav.micdrop.core.SettingsStore
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Strings
import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The keyboard listens by itself, and a whistle presses Return. In a pretend room, with pretend answers. */
class ListeningTest {
    private val Bench.own get() = shown.own

    /** With both switches, and as it was said. */
    private fun listening(
        text: String = "", kind: BoxKind = BoxKind(), byItself: Boolean = true, whistle: Boolean = true,
        folder: File = Files.createTempDirectory("micdrop").toFile(), test: Bench.(PretendBox) -> Unit,
    ) {
        SettingsStore(folder).update { it.copy(style = WritingStyle.RAW, listensByItself = byItself, whistlePressesReturn = whistle) }
        bench(text, kind, folder) { box ->
            transcript = "Hello." // Raw has no dot at the end
            test(box)
        }
    }

    private fun Bench.reopen() {
        controller.closed()
        controller.opened()
        pass(1)
    }

    /** Until it has noticed the voice. */
    private fun Bench.talk(milliseconds: Long = 1000) {
        recorder.room = Sound.VOICE
        pass(milliseconds)
    }

    /** One sentence, and the pause after it. */
    private fun Bench.say() {
        talk()
        recorder.room = Sound.QUIET
        pass(1600)
    }

    private fun Bench.whistle() {
        recorder.room = Sound.WHISTLE
        pass(500)
        recorder.room = Sound.QUIET
        pass(500)
    }

    // Listening

    @Test fun `it is off until it is turned on`() = bench { box ->
        recorder.room = Sound.VOICE
        pass(3000)
        recorder.room = Sound.WHISTLE
        pass(3000)
        assertEquals(0, recorder.opened)
        assertEquals(Own.OFF, own)
        assertEquals("", box.text)
    }

    @Test fun `every pause writes what was said`() = listening { box ->
        pass(5000)
        assertEquals(Own.QUIET, own)
        assertTrue(history.all().isEmpty() && asked.isEmpty(), "Nobody talks, so there is nothing to keep or to ask")
        assertFalse(shown.isBusy)
        talk()
        assertEquals(Own.TALKING, own)
        assertEquals(listOf(Status.RECORDING), history.all().map { it.status }, "Safe from the first word on")
        assertTrue(shown.isBusy && controller.state.voice > 0)
        assertEquals("", box.text, "It isn't written while it is said")
        recorder.room = Sound.QUIET
        pass(1600)
        assertText("Hello", box)
        assertEquals(Own.QUIET, own)
        transcript = "How are you?"
        say()
        assertText("Hello How are you?", box)
        assertEquals(0, shown.sentences)
        assertEquals(listOf(Status.DONE, Status.DONE), history.all().map { it.status })
        assertEquals(listOf("audio/ogg", "audio/ogg"), history.all().map { it.mimeType })
        assertNull(shown.row, "The row would take the place of all else")
        assertEquals(1, recorder.opened, "The microphone stays on between them")
    }

    /** A voice is noticed a little later than it begins. */
    @Test fun `the beginning of a word isn't lost`() = listening {
        recorder.shrinks = false
        pass(5000)
        talk(300)
        recorder.room = Sound.QUIET
        pass(1600)
        val record = history.all().single()
        assertEquals("audio/wav", record.mimeType, "Where a phone can't make it smaller")
        assertTrue(record.seconds in 2.0..3.5, "${record.seconds}: what came before is in it, but no more than a second and a half")
    }

    @Test fun `they are typed in the order they were said`() = listening { box ->
        hears("One." to 5000, "Two." to 100)
        say()
        say()
        assertEquals(2, shown.sentences)
        assertEquals("", box.text)
        pass(3000)
        assertEquals(0, shown.sentences)
        assertText("One Two", box)
    }

    /** "Mic drop, …" works here as well, and in its turn. */
    /** As long as a recording may be, and then it goes on. */
    @Test fun `without a pause it is written after a while`() = listening { box ->
        settings { it.copy(maxRecordingSeconds = 30) }
        reopen()
        talk(31_500)
        assertText("Hello", box)
        assertEquals(Own.TALKING, own)
    }

    @Test fun `an order without a tap`() = listening { box ->
        hears("One." to 4000, "Two." to 100, "Mic drop, undo that." to 100, "Three." to 3000)
        repeat(4) { say() }
        pass(3000)
        assertText("One Three", box)
        assertEquals(Own.QUIET, own)
        // One that can't be done says so, it goes on, and a whistle sends nothing
        hears("Mic drop." to 1000)
        talk()
        whistle()
        pass(600)
        assertEquals(Mic.Message(Strings.Message.orderEmpty), mic)
        pass(1000)
        assertText("One Three", box)
        assertEquals(0, box.returns)
        assertEquals(Own.QUIET, own)
    }

    /** What was said without a tap before it is still written, but says nothing then: the mic is busy. */
    @Test fun `what was said before doesn't end a dictation`() = listening {
        hears("Mic drop." to 3000)
        say()
        controller.dictation.holdMic()
        pass(4000)
        assertEquals(0, shown.sentences)
        assertTrue(mic is Mic.Recording)
        controller.dictation.cancel()
        assertEquals(Mic.Idle, mic)
    }

    @Test fun `a dictation waits for what was said before it`() = listening { box ->
        hears("One." to 4000, "Two." to 100)
        say()
        controller.dictation.holdMic()
        pass(1000)
        controller.dictation.tapMic()
        pass(500)
        assertEquals("", box.text)
        pass(2000)
        assertText("One Two", box)
    }

    @Test fun `typing ends it, but return and delete don't`() = listening(kind = BoxKind()) { box ->
        pass(1000)
        controller.returnKey()
        typing.backspace()
        pass(1000)
        assertEquals(Own.QUIET, own)
        talk()
        type("a")
        assertEquals(Own.OFF, own)
        assertText("A Hello", box) // what was said until then is written
        assertEquals(1, history.all().size)
        pass(3000)
        assertEquals(Own.OFF, own)
        assertText("A Hello", box)
        // Sent with the button of the app: the next message can be said again
        recorder.room = Sound.QUIET
        pass(2000)
        box.send()
        pass(100)
        assertEquals(Own.QUIET, own)
    }

    /** That isn't sending: the next word is typed, too. */
    @Test fun `a box that was emptied by hand isn't a new one`() = listening { box ->
        pass(1000)
        type("ab")
        pass(3000)
        typing.startDeleting()
        pass(2000)
        typing.stopDeleting()
        pass(2000)
        assertEquals("", box.text)
        assertEquals(Own.OFF, own)
    }

    @Test fun `✕ drops what is said and what is written`() = listening { box ->
        hears("One." to 4000, "Two." to 4000)
        say()
        talk()
        assertEquals(1, shown.sentences)
        controller.dictation.cancel()
        assertEquals(Own.OFF, own)
        assertFalse(shown.isBusy)
        pass(6000)
        assertEquals("", box.text)
        assertTrue(history.all().isEmpty())
        recorder.room = Sound.QUIET
        controller.dictation.tapMic()
        pass(100)
        assertEquals(Own.QUIET, own)
        hears()
        say()
        assertText("Hello", box)
    }

    /** Never typed into another box than the one it was said in. */
    @Test fun `another box gets nothing of it`() = listening { first ->
        hears("One." to 2000, "Two." to 100)
        talk()
        val second = PretendBox()
        go(second)
        assertEquals(1, shown.sentences)
        recorder.room = Sound.QUIET
        pass(2100)
        assertEquals("", first.text + second.text)
        assertEquals(listOf(Status.DONE), history.all().map { it.status })
        assertEquals(Mic.Message(Strings.Message.savedToHistory), mic)
        say()
        assertText("Two", second)
        assertEquals("", first.text)
        assertEquals(1, recorder.opened, "It stays on from one to the next")
    }

    /** The boxes of a web page are all the same to Android. */
    @Test fun `a box that was started afresh gets nothing either`() = listening { box ->
        talk()
        restart(box)
        recorder.room = Sound.QUIET
        pass(1000)
        assertEquals("", box.text)
        assertEquals(Mic.Message(Strings.Message.savedToHistory), mic)
        assertEquals(Own.QUIET, own)
        say()
        assertText("Hello", box)
    }

    @Test fun `closed meanwhile it is in History, and the next time it says so`() = listening { box ->
        talk()
        controller.closeBox()
        controller.closed()
        assertEquals(Own.OFF, own)
        pass(100)
        assertFalse(recorder.isListening)
        assertEquals(listOf(Status.DONE), history.all().map { it.status })
        assertEquals("", box.text)
        recorder.room = Sound.QUIET
        pass(5000)
        assertEquals(1, recorder.opened)
        go(box)
        controller.opened()
        pass(100)
        assertEquals(Mic.Message(Strings.Message.savedToHistory), mic)
        assertEquals(Own.QUIET, own)
    }

    /** The same box, but another visit. */
    @Test fun `what was said before it closed isn't typed after it opened again`() = listening { box ->
        hears("One." to 3000)
        talk()
        controller.closed()
        recorder.room = Sound.QUIET
        pass(100)
        controller.opened()
        pass(4000)
        assertEquals("", box.text)
        assertEquals(listOf(Status.DONE), history.all().map { it.status })
    }

    @Test fun `after 30 seconds without a voice the microphone goes off`() = listening(whistle = false) {
        pass(29_000)
        assertEquals(Own.QUIET, own)
        say()
        pass(29_000)
        assertEquals(Own.QUIET, own)
        pass(2000)
        assertEquals(Own.OFF, own)
        assertFalse(recorder.isListening)
        pass(5000)
        assertEquals(1, recorder.opened)
        go(PretendBox())
        pass(100)
        assertEquals(Own.QUIET, own)
    }

    /** A code comes in a box for numbers. Private browsing asks keyboards to remember nothing. */
    @Test fun `not for passwords, numbers and private boxes`() = listening(kind = BoxKind(isPassword = true)) {
        pass(1000)
        for (kind in listOf(BoxKind(isNumeric = true, holdsWriting = false), BoxKind(isPrivate = true))) {
            go(PretendBox(), kind)
            pass(1000)
        }
        assertEquals(0, recorder.opened)
        go(PretendBox())
        pass(100)
        assertEquals(Own.QUIET, own)
        go(PretendBox(), BoxKind(isPassword = true))
        pass(100)
        assertFalse(recorder.isListening)
        // There the mic is for one dictation, as always
        val private = PretendBox()
        go(private, BoxKind(isPrivate = true))
        dictate()
        assertText("Hello", private)
    }

    @Test fun `not over music, and not while another app records, unless asked`() = listening {
        reopen() // the first look was before
        controller.closed()
        pass(100)
        val before = recorder.opened
        for (busy in listOf<(Boolean) -> Unit>({ around.isPlaying = it }, { around.isRecorded = it })) {
            busy(true)
            controller.opened()
            pass(2000)
            assertEquals(Own.OFF, own)
            controller.closed()
            busy(false)
        }
        assertEquals(before, recorder.opened)
        around.isPlaying = true
        controller.opened()
        controller.dictation.tapMic()
        pass(5000)
        assertEquals(Own.QUIET, own, "It plays on, and nobody ends it for that")
        controller.dictation.tapMic()
        pass(2000)
        assertEquals(Own.OFF, own, "The user ended it")
        assertEquals(Mic.Idle, mic)
    }

    @Test fun `a call and a dark screen end it, and then it goes on`() = listening {
        pass(1000)
        for (ends in listOf<(Boolean) -> Unit>({ around.isCalling = it }, { around.isScreenOn = !it })) {
            ends(true)
            pass(600)
            assertFalse(recorder.isListening)
            ends(false)
            pass(600)
            assertEquals(Own.QUIET, own)
        }
    }

    @Test fun `a noise is nothing to talk about`() = listening { box ->
        transcript = ""
        say()
        assertEquals(0, shown.sentences)
        assertEquals(Mic.Idle, mic)
        assertEquals(Own.QUIET, own)
        assertEquals("", box.text)
    }

    @Test fun `without a connection it says so and stops`() = listening {
        offline = true
        say()
        assertEquals(0, shown.sentences)
        assertEquals(Mic.Message(Strings.Message.offlineSaved), mic)
        pass(600)
        assertEquals(Own.OFF, own)
        assertEquals(listOf(Status.TRANSCRIBE_FAILED), history.all().map { it.status })
    }

    @Test fun `with History off nothing is kept`() = listening { box ->
        settings { it.copy(keepsHistory = false) }
        say()
        assertText("Hello", box)
        transcript = "" // a cough
        say()
        pass(1000)
        assertTrue(history.all().isEmpty())
    }

    /** Held, the mic is what it always was. It has the microphone for itself. */
    @Test fun `a dictation that was asked for`() = listening { box ->
        pass(1000)
        recorder.slow = 300
        controller.dictation.holdMic()
        assertEquals(Own.OFF, own)
        pass(1000)
        assertTrue(mic is Mic.Recording && recorder.isRecording)
        controller.dictation.tapMic()
        assertText("Hello", box)
        assertEquals(WritingStyle.RAW, shown.row?.way)
        pass(5000)
        assertEquals(Own.OFF, own, "The row is there")
        controller.styles.close()
        pass(1000)
        assertEquals(Own.QUIET, own)
        // Dropped, it still has the microphone for a moment
        controller.dictation.holdMic()
        pass(1000)
        controller.dictation.cancel()
        pass(1500)
        assertEquals(Own.QUIET, own)
        assertFalse(recorder.isRecording)
    }

    /** Then there is nothing in its place. */
    @Test fun `the row comes when it has stopped listening`() = listening { box ->
        talk()
        type("a")
        assertText("A Hello", box)
        assertEquals(WritingStyle.RAW, shown.row?.way)
    }

    /** "It should only come back when I call it back. It shouldn't come back every time it goes to a new input field." */
    @Test fun `a dropped mic stays away until it is called back`() {
        for (drops in listOf("a tap", "the cross")) {
            val folder = Files.createTempDirectory("micdrop").toFile()
            fun Bench.staysOff(why: String) = repeat(6) {
                pass(500)
                assertTrue(own == Own.OFF && !shown.hearsWhistles && !recorder.isListening, "$why, after $drops")
            }
            listening(folder = folder) { box ->
                pass(2000) // sooner, the tap was meant to begin it
                if (drops == "a tap") {
                    controller.dictation.tapMic()
                    assertTrue(shown.isTappedOff)
                } else {
                    talk()
                    controller.dictation.cancel()
                    assertFalse(shown.isTappedOff)
                    recorder.room = Sound.QUIET
                }
                staysOff("The same box")
                box.insert("Hi")
                pass(1000)
                box.send()
                staysOff("The message was sent")
                go(PretendBox())
                staysOff("Another box")
                reopen()
                staysOff("The keyboard opened again")
                val kept = SettingsStore(folder)
                assertTrue(kept.isMicDropped, "Also when Android ends the keyboard")
                controller.dictation.tapMic()
                pass(100)
                assertEquals(Own.QUIET, own)
                assertFalse(kept.isMicDropped)
                val next = PretendBox()
                go(next)
                pass(600)
                assertEquals(Own.QUIET, own)
                say()
                assertText("Hello", next)
            }
        }
    }

    @Test fun `a tap right after it began by itself was meant to begin it`() = listening {
        pass(700)
        controller.dictation.tapMic()
        assertEquals(Own.QUIET, own)
        pass(500)
        controller.dictation.tapMic()
        assertEquals(Own.OFF, own)
    }

    /** For one dictation as always: that calls nothing back. */
    @Test fun `it stays dropped where it can't listen`() = listening {
        pass(2000)
        controller.dictation.tapMic()
        val code = PretendBox()
        go(code, BoxKind(isNumeric = true, holdsWriting = false))
        dictate()
        assertText("Hello", code)
        go(PretendBox())
        pass(2000)
        assertEquals(Own.OFF, own)
        // The switch starts it anew
        controller.closed()
        settings { it.copy(listensByItself = false) }
        controller.closed()
        settings { it.copy(listensByItself = true) }
        pass(100)
        assertEquals(Own.QUIET, own)
    }

    // The microphone

    /** From one box to the next and back, faster than the microphone opens. */
    @Test fun `quick changes never leave it stuck`() = listening {
        recorder.slow = 700
        val kinds = listOf(BoxKind(), BoxKind(isPassword = true), BoxKind())
        repeat(200) { round ->
            when (round * 7 % 5) {
                0 -> controller.closed()
                1, 2 -> controller.opened()
                3 -> go(PretendBox(), kinds[round % 3])
                else -> controller.dictation.tapMic()
            }
            pass(round * 137L % 900)
        }
        controller.dictation.cancel()
        controller.closed()
        pass(10_000)
        assertFalse(recorder.isListening || recorder.isRecording)
        SettingsStore(folder).isMicDropped = false
        val box = PretendBox()
        go(box)
        controller.opened()
        pass(3000)
        assertEquals(Own.QUIET, own)
        say()
        assertText("Hello", box)
        controller.closed()
        pass(2000)
        assertFalse(recorder.isListening)
    }

    @Test fun `without a microphone it says so, and doesn't try again and again`() = listening {
        controller.closed()
        pass(100)
        recorder.fails = true
        controller.opened()
        pass(100)
        assertEquals(Mic.Message(Strings.Message.microphoneUnavailable), mic)
        val before = recorder.opened
        pass(5000)
        assertEquals(before, recorder.opened)
        recorder.fails = false
        controller.dictation.tapMic()
        pass(100)
        assertEquals(Own.QUIET, own)
    }

    /** One that never answers is given up, and let go of should it come after all. */
    @Test fun `a microphone that hangs`() = listening {
        controller.closed()
        pass(100)
        recorder.slow = 8000
        controller.opened()
        pass(5100)
        assertEquals(Mic.Message(Strings.Message.microphoneUnavailable), mic)
        pass(12_000)
        assertFalse(recorder.isListening)
        // Nor does one that doesn't end stop the next
        recorder.slow = 0
        controller.dictation.tapMic()
        pass(100)
        recorder.slow = 8000
        controller.closed()
        pass(3100)
        recorder.slow = 0
        recorder.isListening = false
        controller.opened()
        pass(100)
        assertEquals(Own.QUIET, own)
    }

    @Test fun `somebody else takes the microphone`() = listening { box ->
        talk()
        recorder.takeAway()
        assertEquals(Own.OFF, own)
        assertEquals(Mic.Message(Strings.Message.microphoneStoppedEarly), mic)
        assertText("Hello", box)
        pass(3000)
        assertEquals(1, recorder.opened)
    }

    @Test fun `a silent microphone is opened again, and given up in the end`() = listening {
        recorder.room = Sound.NOTHING
        pass(3600)
        assertEquals(2, recorder.opened)
        assertEquals(Own.QUIET, own)
        recorder.room = Sound.QUIET
        pass(10_000)
        assertEquals(2, recorder.opened)
        recorder.room = Sound.NOTHING
        pass(15_000)
        assertEquals(Own.OFF, own)
        assertFalse(recorder.isListening)
        assertTrue(recorder.opened <= 4)
    }

    // The whistle

    @Test fun `a whistle presses Return`() = listening(byItself = false, kind = BoxKind(returnActs = true)) { box ->
        pass(600)
        assertTrue(shown.hearsWhistles)
        assertEquals(Own.OFF, own)
        say()
        assertTrue(history.all().isEmpty() && asked.isEmpty(), "Only the whistle counts")
        type("a")
        whistle()
        assertEquals(1, box.returns)
        pass(3000)
        assertEquals(1, box.returns, "Once")
        assertEquals(Mic.Idle, mic)
        whistle()
        assertEquals(2, box.returns)
        pass(61_000)
        assertFalse(shown.hearsWhistles || recorder.isListening)
        type("b")
        pass(600)
        assertTrue(shown.hearsWhistles)
    }

    /** WhatsApp, say, when "Enter is send" is off. */
    @Test fun `no new line where Return doesn't send`() = listening("On my way", byItself = false) { box ->
        pass(600)
        recorder.room = Sound.WHISTLE
        pass(500)
        recorder.room = Sound.QUIET
        assertEquals("On my way\n", box.text)
        pass(700)
        assertText("On my way", box)
        assertEquals(Mic.Message(Strings.Message.cannotSend), mic)
        assertTrue(shown.hearsWhistles, "It goes on")
        // What was typed after it stays, with the line
        pass(3000)
        recorder.room = Sound.WHISTLE
        pass(400)
        recorder.room = Sound.QUIET
        type("x")
        pass(1000)
        assertText("On my way\nX", box)
    }

    /** Without waiting for the pause. */
    @Test fun `the words before the whistle come first`() = listening(kind = BoxKind(returnActs = true)) { box ->
        hears("One." to 3000, "Two." to 100)
        say()
        talk()
        whistle()
        assertEquals("", box.text)
        assertEquals(0, box.returns)
        pass(3000)
        assertEquals("One Two", box.text)
        assertEquals(1, box.returns)
        assertEquals(Own.QUIET, own)
    }

    /** What is sent can't be taken back. */
    @Test fun `nothing is sent without its words`() = listening(kind = BoxKind(returnActs = true)) { first ->
        talk()
        offline = true
        whistle()
        pass(3000)
        assertEquals(0, first.returns)
        // And not in another box
        offline = false
        hears("One." to 2000)
        controller.dictation.tapMic()
        pass(600)
        talk()
        whistle()
        val second = PretendBox()
        go(second, BoxKind(returnActs = true))
        pass(4000)
        assertEquals(0, first.returns + second.returns)
        assertEquals("", first.text + second.text)
        // Nor when the words are in, and the app was left right after
        hears("One." to 2000)
        talk()
        whistle()
        for (time in 0..300) if (second.text.isEmpty()) pass(10)
        assertEquals("One", second.text)
        go(first, BoxKind(returnActs = true))
        pass(1000)
        assertEquals(0, first.returns + second.returns)
    }

    /** Its ringtone sounds like one, now and then. */
    @Test fun `no whistle of the phone itself`() = listening("Hi", kind = BoxKind(returnActs = true)) { box ->
        pass(1000)
        around.isMakingSound = true
        whistle()
        around.isMakingSound = false
        recorder.room = Sound.WHISTLE
        pass(1000)
        recorder.room = Sound.QUIET
        assertEquals(0, box.returns)
        pass(3000)
        whistle()
        assertEquals(1, box.returns)
    }
}
