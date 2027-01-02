package com.bivav.micdrop.wear

import com.bivav.micdrop.core.WritingLanguage
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

@OptIn(ExperimentalCoroutinesApi::class)
class WatchDictationTest {
    private class PretendRecorder : Recorder {
        var isRecording = false
        var made = 0
        var dropped = 0
        override val level get() = if (isRecording) 0.5f else 0f
        override fun start(): Boolean = true.also { isRecording = true }
        override fun stop(): Recording = Recording(byteArrayOf(made.toByte()), seconds = 2.0).also { isRecording = false; made++ }
        override fun cancel() {
            isRecording = false
            dropped++
        }
    }

    /** The phone. Each answer waits until the test gives it. */
    private class PretendPhone : Writer {
        val asked = mutableListOf<Pair<Recording, Request>>()
        var answer = CompletableDeferred<Written>()
        override suspend fun write(recording: Recording, request: Request): Written {
            asked += recording to request
            return answer.await().also { answer = CompletableDeferred() }
        }
    }

    private class PretendBox(var text: String = "") : Box {
        override var id = 1
        override fun before() = text
        override fun type(words: String) { text += words }
        override fun delete(count: Int) { text = text.dropLast(count) }
    }

    private class Bench(scope: TestScope) {
        val recorder = PretendRecorder()
        val phone = PretendPhone()
        val box = PretendBox()
        val dictation = WatchDictation(scope.backgroundScope, recorder, phone, box) // a phone that never answers stops with the test
    }

    private fun bench(test: suspend TestScope.(Bench) -> Unit) = runTest { test(Bench(this)) }

    @Test fun `a tap listens, a tap finishes, the phone writes and the text is typed into the box`() = bench { b ->
        b.dictation.tap()
        assertEquals(State.Listening(isRaw = false), b.dictation.state.value)
        assertTrue(b.recorder.isRecording)
        b.dictation.tap()
        runCurrent()
        assertEquals(State.Writing(isRaw = false), b.dictation.state.value)
        assertEquals(1, b.phone.asked.size)
        b.phone.answer.complete(Written.Text("Yes, I'll be there at eight."))
        runCurrent()
        assertEquals("Yes, I'll be there at eight.", b.box.text)
        assertEquals(State.Idle, b.dictation.state.value)
    }

    @Test fun `a hold listens for Raw, and the phone is asked for Raw`() = bench { b ->
        b.dictation.hold()
        assertEquals(State.Listening(isRaw = true), b.dictation.state.value)
        b.dictation.tap()
        runCurrent()
        assertTrue(b.phone.asked.single().second.isRaw)
    }

    @Test fun `after text in the box, the next words come after a space`() = bench { b ->
        b.box.text = "Hi!"
        b.dictation.tap()
        b.dictation.tap()
        runCurrent()
        b.phone.answer.complete(Written.Text("On my way."))
        runCurrent()
        assertEquals("Hi! On my way.", b.box.text)
    }

    @Test fun `without the phone the recording is kept, and a tap sends the same one again`() = bench { b ->
        b.dictation.tap()
        b.dictation.tap()
        runCurrent()
        b.phone.answer.complete(Written.PhoneAway)
        runCurrent()
        assertEquals(State.Kept(isRaw = false, why = Why.PHONE_AWAY), b.dictation.state.value)
        b.dictation.tap()
        runCurrent()
        assertEquals(State.Writing(isRaw = false), b.dictation.state.value)
        assertFalse(b.recorder.isRecording) // nothing new is recorded
        assertSame(b.phone.asked[0].first, b.phone.asked[1].first)
        b.phone.answer.complete(Written.Text("Hello."))
        runCurrent()
        assertEquals("Hello.", b.box.text)
    }

    @Test fun `when writing fails the recording is kept too, with what went wrong`() = bench { b ->
        b.dictation.tap()
        b.dictation.tap()
        runCurrent()
        b.phone.answer.complete(Written.Failed("No connection — try again"))
        runCurrent()
        assertEquals(State.Kept(isRaw = false, why = Why.FAILED, message = "No connection — try again"), b.dictation.state.value)
    }

    @Test fun `stop while it listens sends nothing`() = bench { b ->
        b.dictation.tap()
        b.dictation.cancel()
        runCurrent()
        assertEquals(State.Idle, b.dictation.state.value)
        assertEquals(1, b.recorder.dropped)
        assertTrue(b.phone.asked.isEmpty())
    }

    @Test fun `stop drops a kept recording, and the next tap records a new one`() = bench { b ->
        b.dictation.tap()
        b.dictation.tap()
        runCurrent()
        b.phone.answer.complete(Written.PhoneAway)
        runCurrent()
        b.dictation.cancel()
        assertEquals(State.Idle, b.dictation.state.value)
        b.dictation.tap()
        assertEquals(State.Listening(isRaw = false), b.dictation.state.value)
    }

    @Test fun `a tap while the phone writes does nothing`() = bench { b ->
        b.dictation.tap()
        b.dictation.tap()
        runCurrent()
        b.dictation.tap()
        runCurrent()
        assertEquals(State.Writing(isRaw = false), b.dictation.state.value)
        assertEquals(1, b.phone.asked.size)
    }

    @Test fun `the text is never typed into another box than the one it started in`() = bench { b ->
        b.dictation.tap()
        b.dictation.tap()
        runCurrent()
        b.box.id = 2
        b.phone.answer.complete(Written.Text("Secret plans."))
        runCurrent()
        assertEquals("", b.box.text)
        assertEquals(State.Idle, b.dictation.state.value)
    }

    @Test fun `undo takes back the last words it typed, once`() = bench { b ->
        b.box.text = "Hi!"
        b.dictation.tap()
        b.dictation.tap()
        runCurrent()
        b.phone.answer.complete(Written.Text("On my way."))
        runCurrent()
        assertTrue(b.dictation.canUndo)
        b.dictation.undo()
        assertEquals("Hi!", b.box.text)
        assertFalse(b.dictation.canUndo)
    }

    @Test fun `delete takes the last word, and space adds one`() = bench { b ->
        b.box.text = "See you soon"
        b.dictation.deleteWord()
        assertEquals("See you ", b.box.text)
        b.dictation.deleteWord()
        assertEquals("See ", b.box.text)
        b.dictation.space()
        assertEquals("See  ", b.box.text)
    }

    @Test fun `Raw and the language in the options go with the next dictation`() = bench { b ->
        assertNull(b.dictation.language.value)
        b.dictation.nextLanguage()
        assertEquals(WritingLanguage.entries.first(), b.dictation.language.value)
        b.dictation.isRaw.value = true
        b.dictation.tap()
        assertIs<State.Listening>(b.dictation.state.value)
        b.dictation.tap()
        runCurrent()
        val request = b.phone.asked.single().second
        assertTrue(request.isRaw)
        assertEquals(WritingLanguage.entries.first(), request.language)
    }

    @Test fun `the languages go round, back to the spoken one`() = bench { b ->
        repeat(WritingLanguage.entries.size) { b.dictation.nextLanguage() }
        assertEquals(WritingLanguage.entries.last(), b.dictation.language.value)
        b.dictation.nextLanguage()
        assertNull(b.dictation.language.value)
    }
}
