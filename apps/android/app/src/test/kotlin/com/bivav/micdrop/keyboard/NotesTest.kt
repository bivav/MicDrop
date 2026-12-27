package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.DictationRecord.Status
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Voice notes that were shared to MicDrop, above the keys. */
class NotesTest {
    private val Bench.notes get() = controller.state.notes.value
    private val Bench.showsNotes get() = controller.state.showsNotes

    private fun Bench.share(count: Int = 1) = repeat(count) {
        val sound = File(folder, "shared").apply { writeBytes(ByteArray(3000)) }
        history.addVoiceNote(sound, "audio/ogg", 7.0, System.currentTimeMillis() + it)
    }

    private fun Bench.reopen() {
        controller.closed()
        pass(10)
        controller.opened()
        pass(10)
    }

    @Test fun `it is read above the keys and never typed`() = bench { box ->
        transcript = "um bholi aaija, in Nepali"
        share()
        meanwhile = { assertEquals(listOf(Status.PENDING), notes.map { it.status }) } // it says that it is being written down
        reopen()
        assertTrue(showsNotes)
        assertEquals("um bholi aaija, in Nepali", Notes.words(notes))
        assertEquals(listOf("transcriptions"), asked)
        assertText("", box)
        controller.typing.type("h")
        assertText("H", box) // a sentence starts
        assertTrue(showsNotes)
    }

    @Test fun `it stays while the answer is said`() = bench { box ->
        share()
        reopen()
        dictate()
        assertText("Hello there.", box)
        assertEquals(1, notes.size)
        assertTrue(showsNotes)
    }

    @Test fun `it stays until it is closed`() = bench {
        share()
        reopen()
        reopen()
        assertTrue(showsNotes)
        controller.notes.close()
        assertFalse(showsNotes)
        reopen()
        assertFalse(showsNotes)
        assertEquals(listOf(Status.DONE), history.all().map { it.status }) // it is in History
    }

    @Test fun `one that is closed while it is written down doesn't come back`() = bench {
        share()
        meanwhile = { controller.notes.close() }
        reopen()
        assertFalse(showsNotes)
        assertEquals(listOf(Status.DONE), history.all().map { it.status })
    }

    @Test fun `it goes by itself`() = bench {
        share()
        reopen()
        controller.closed()
        pass(Design.Time.voiceNoteShown)
        controller.opened()
        pass(10)
        assertFalse(showsNotes)
    }

    @Test fun `several are below each other, the oldest first`() = bench {
        share(2)
        reopen()
        assertEquals("$transcript\n\n$transcript", Notes.words(notes))
        assertEquals(notes.sortedBy { it.createdAt }, notes)
        assertEquals(Strings.VoiceNote.several, Notes.title(notes))
    }

    @Test fun `without a connection it can be tried again`() = bench {
        offline = true
        share()
        reopen()
        assertEquals(listOf(Status.TRANSCRIBE_FAILED), notes.map { it.status })
        assertTrue(history.audioFile(notes.single().id).exists())
        offline = false
        controller.notes.retry()
        assertEquals(listOf(Status.PENDING), notes.map { it.status })
        pass(10)
        assertEquals(transcript, Notes.words(notes))
    }

    @Test fun `it needs no microphone`() = bench {
        hasMicrophone = false
        share()
        reopen()
        assertEquals(Mic.NeedsSetup(Strings.Message.allowMicrophone), mic)
        assertEquals(transcript, Notes.words(notes))
    }

    @Test fun `it makes way for passwords, emoji search and editing`() = bench {
        share()
        settings { it.copy(keepsClipboard = true) }
        copy("copied")
        go(PretendBox(), BoxKind(isPassword = true))
        assertFalse(showsNotes)
        go(PretendBox())
        assertTrue(showsNotes)
        controller.searchEmoji()
        assertFalse(showsNotes)
        controller.closeEmojiSearch()
        assertTrue(showsNotes)
        controller.openClipboard()
        pass(10)
        assertTrue(showsNotes)
        controller.clips.edit(copied.list!!.recent.single())
        assertFalse(showsNotes)
    }

    @Test fun `the app may be writing it down`() = bench {
        share()
        val record = history.all().single()
        history.update(record.copy(processingUntil = System.currentTimeMillis() + 60_000))
        reopen()
        assertEquals(listOf(Status.PENDING), notes.map { it.status })
        assertEquals(emptyList(), asked)
        history.update(record.copy(status = Status.DONE, cleaned = "done there"))
        pass(2500)
        assertEquals("done there", Notes.words(notes))
    }
}
