package com.bivav.micdrop.core

import com.bivav.micdrop.core.DictationRecord.Status
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import mockwebserver3.MockResponse

class DictationPipelineTest {
    private val openAI = FakeOpenAI()
    private val store = HistoryStore(temporaryFolder())
    private val now = 1_800_000_000_000
    private fun begin(rawMode: Boolean = false) = store.begin("audio/ogg", rawMode, now).id.also { store.audioFile(it).writeText("AUDIO") }
    private fun pipeline(settings: AppSettings = AppSettings()) = DictationPipeline(openAI.client(), store, settings) { now }
    private fun process(id: String, settings: AppSettings = AppSettings()) = runBlocking { pipeline(settings).process(id) }
    private fun stored(id: String) = store.all().first { it.id == id }
    private fun said(text: String) { openAI.transcript = MockResponse(body = """{"text":"$text"}""") }

    @AfterTest fun stop() = openAI.close()

    @Test fun aDictationIsCleanedUpAndItsRecordingDeleted() {
        val id = begin()
        assertEquals(PipelineOutcome.Insert("Hey, yeah."), process(id))
        val record = stored(id)
        assertEquals(listOf<Any?>(Status.DONE, "hey so um yeah", "Hey, yeah.", null),
            listOf(record.status, record.raw, record.cleaned, record.processingUntil))
        assertFalse(store.audioFile(id).exists())
        assertEquals(PipelineOutcome.Nothing, process(id)) // finished: not done again
        assertEquals(2, openAI.seen.size)
    }

    private fun voiceNote() = store.addVoiceNote(File(temporaryFolder(), "note.opus").apply { writeText("OggS") }, "audio/ogg", 42.0, now).id

    @Test fun aVoiceNoteIsWrittenDownAsItWasSaid() {
        said("um bholi aaija, write it in Nepali")
        val id = voiceNote()
        process(id)
        val record = stored(id)
        assertTrue(record.isVoiceNote && record.status == Status.DONE)
        assertEquals("um bholi aaija, write it in Nepali", record.cleaned, "What they said is no command")
        assertEquals(1, openAI.seen.size, "Not tidied")
        assertFalse(store.audioFile(id).exists())
    }

    @Test fun aVoiceNoteThatFailedCanBeTriedAgain() {
        openAI.transcript = FakeOpenAI.refusal(500)
        val id = voiceNote()
        process(id)
        assertEquals(Status.TRANSCRIBE_FAILED, stored(id).status)
        assertTrue(store.audioFile(id).exists())
        said("aaija")
        assertEquals(PipelineOutcome.Insert("aaija"), process(id))
    }

    @Test fun silenceTypesNothing() {
        said("  ")
        val id = begin()
        assertEquals(PipelineOutcome.Nothing, process(id))
        assertEquals(Status.EMPTY, stored(id).status)
        assertFalse(store.audioFile(id).exists())
        assertEquals(1, openAI.seen.size)
    }

    @Test fun aFailedTranscriptionKeepsTheRecording() {
        openAI.transcript = FakeOpenAI.refusal(500)
        val id = begin()
        assertIs<DictationError.Server>(assertIs<PipelineOutcome.Failed>(process(id)).error)
        assertEquals(Status.TRANSCRIBE_FAILED, stored(id).status)
        assertNotNull(stored(id).lastError)
        assertNull(stored(id).processingUntil)
        assertTrue(store.audioFile(id).exists())
        said("hey")
        assertEquals(PipelineOutcome.Insert("Hey, yeah."), process(id))
        assertNull(stored(id).lastError)
    }

    @Test fun aFailedCleanupTypesWhatWasSaidAndOnlyCleanupIsRetried() {
        val id = begin()
        for (failure in listOf(FakeOpenAI.refusal(500), FakeOpenAI.answer(""))) {
            openAI.chat = failure
            assertEquals(PipelineOutcome.Insert("hey so um yeah"), process(id))
            assertEquals(Status.RAW_ONLY, stored(id).status)
        }
        openAI.seen.clear()
        openAI.chat = FakeOpenAI.answer("Hey.")
        assertEquals(PipelineOutcome.Insert("Hey."), process(id))
        assertEquals(listOf(FakeOpenAI.CHAT), openAI.seen.map { it.path })
    }

    @Test fun rawModeOnlyDropsTheCommand() {
        said("um hi in Nepali")
        val id = begin(rawMode = true)
        assertEquals(PipelineOutcome.Insert("um hi"), process(id))
        assertEquals(1, openAI.seen.size)
        assertEquals("um hi in Nepali", stored(id).raw)
    }

    @Test fun theSettingsAndTheCommandChooseThePrompt() {
        said("k cha bro in Nepali")
        process(begin(), AppSettings(WritingStyle.BALANCED))
        assertContains(openAI.seen.last().body, """<transcript>\nk cha bro\n</transcript>""")
        assertContains(openAI.seen.last().body, "Devanagari")
        process(begin(), AppSettings(WritingStyle.POLISH, "MY PROMPT"))
        assertContains(openAI.seen.last().body, "MY PROMPT")
    }

    /** Otherwise the app would take over a dictation the keyboard is working on, and pay for it twice. */
    @Test fun whileItIsWrittenDownNobodyElseCan() = runBlocking {
        val open = CountDownLatch(1)
        openAI.gate = open
        val id = begin()
        store.audioFile(id).writeBytes(ByteArray(1_200_000)) // five minutes
        val first = async(Dispatchers.IO) { pipeline().process(id) }
        assertTrue(openAI.transcribing.await(10, TimeUnit.SECONDS))
        assertTrue(stored(id).isLeased(now + 45_000 + 29_000))
        assertTrue(store.recoverable(now).isEmpty())
        assertEquals(PipelineOutcome.Nothing, pipeline().process(id))
        open.countDown()
        assertEquals(PipelineOutcome.Insert("Hey, yeah."), first.await())
    }

    @Test fun aCancelledDictationNeverComesBack() = runBlocking {
        val open = CountDownLatch(1)
        openAI.gate = open
        val id = begin()
        var outcome: PipelineOutcome? = null
        val work = launch(Dispatchers.IO) { outcome = pipeline().process(id) }
        assertTrue(openAI.transcribing.await(10, TimeUnit.SECONDS))
        store.delete(id)
        work.cancelAndJoin()
        open.countDown()
        assertNull(outcome)
        assertTrue(store.all().isEmpty())
        assertEquals(PipelineOutcome.Nothing, pipeline().process(id))
    }

    /** Raw is in English letters too, however it was heard, unless others were asked for. */
    @Test fun rawIsInEnglishLetters() {
        for ((heard, typed) in listOf("मलाई भोलि phone गर है" to "malai bholi phone gara hai", "मलाई भोलि phone गर है in Nepali" to "मलाई भोलि phone गर है")) {
            said(heard)
            val id = begin(rawMode = true)
            assertEquals(PipelineOutcome.Insert(typed), process(id))
            assertEquals(listOf<String?>(heard, typed), listOf(stored(id).raw, stored(id).cleaned))
        }
        said("मलाई भोलि phone गर है")
        openAI.chat = FakeOpenAI.answer("")
        assertEquals(PipelineOutcome.Insert("malai bholi phone gara hai"), process(begin()))
    }

    @Test fun whatWasHeardWhileItWasSaidIsNotAskedForAgain() = runBlocking {
        val id = begin(rawMode = true)
        assertEquals(PipelineOutcome.Insert("um hi"), pipeline().process(id, heard = "um hi"))
        assertTrue(openAI.seen.isEmpty())
        assertEquals(Status.DONE, stored(id).status)
        assertFalse(store.audioFile(id).exists())
        // Nothing was heard: the recording is asked instead
        assertEquals(PipelineOutcome.Insert("hey so um yeah"), pipeline().process(begin(rawMode = true), heard = ""))
        assertEquals(listOf(FakeOpenAI.TRANSCRIBE), openAI.seen.map { it.path })
    }

    @Test fun aRewriteIsAskedForWithItsOwnPrompt() = runBlocking {
        openAI.chat = FakeOpenAI.answer("Meeting at 5.")
        assertEquals("Meeting at 5.", openAI.client().rewrite("the meeting is at 5", Rewrite.POLISH, isSpoken = true))
        assertContains(openAI.seen.single().body, """<text>\nthe meeting is at 5\n</text>""")
        assertContains(openAI.seen.single().body, "They press a button again and again")
        assertContains(openAI.seen.single().body, "said aloud")
    }
}
