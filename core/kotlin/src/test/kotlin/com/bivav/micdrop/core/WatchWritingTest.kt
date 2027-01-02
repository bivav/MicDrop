package com.bivav.micdrop.core

import com.bivav.micdrop.core.DictationRecord.Status
import com.bivav.micdrop.core.generated.Strings
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import mockwebserver3.MockResponse

class WatchWritingTest {
    private val openAI = FakeOpenAI()
    private val folder = temporaryFolder()
    private val history = HistoryStore(folder.resolve("history"))
    private val settings = SettingsStore(folder)
    private var hasKey = true
    private val now = 1_800_000_000_000
    private val writing = WatchWriting(history, settings, { DictationPipeline(openAI.client(), history, it) { now } }, { hasKey }) { now }
    private val sound = "AUDIO".toByteArray()
    private fun write(ask: WatchAsk = WatchAsk(isRaw = false, seconds = 2.0)) = runBlocking { writing.write(ask, sound) }

    @AfterTest fun stop() = openAI.close()

    @Test fun theWatchRecordingIsWrittenAsOnThePhoneAndKeptInHistory() {
        assertEquals(WatchReply.Text("Hey, yeah."), write())
        val record = history.all().single()
        assertEquals(listOf<Any?>(Status.DONE, "Hey, yeah.", 2.0), listOf(record.status, record.cleaned, record.seconds))
        assertContains(openAI.seen.first().body, "AUDIO")
    }

    @Test fun withoutAKeyNothingIsSent() {
        hasKey = false
        assertEquals(WatchReply.NoKey, write())
        assertTrue(openAI.seen.isEmpty())
        assertTrue(history.all().isEmpty())
    }

    @Test fun withoutHistoryItIsDeletedOnceWritten() {
        settings.update { it.copy(keepsHistory = false) }
        assertEquals(WatchReply.Text("Hey, yeah."), write())
        assertTrue(history.all().isEmpty())
    }

    @Test fun rawFromTheWatchIsRaw() {
        write(WatchAsk(isRaw = true, seconds = 1.0))
        assertTrue(history.all().single().rawMode)
    }

    @Test fun theLanguageChosenOnTheWatchIsTheOneItIsWrittenIn() {
        write(WatchAsk(isRaw = false, language = WritingLanguage.NEPALI, seconds = 1.0))
        assertContains(openAI.seen.last().body, "Nepali")
        assertEquals(null, settings.load().writesIn) // the phone's own choice stays
    }

    @Test fun silenceSaysNothingWasHeard() {
        openAI.transcript = MockResponse(body = """{"text":" "}""")
        assertEquals(WatchReply.Failed(Strings.Message.nothingHeard), write())
    }

    @Test fun whenOpenAIFailsTheWatchIsTold() {
        openAI.transcript = FakeOpenAI.refusal(500)
        assertIs<WatchReply.Failed>(write())
    }

    @Test fun anAskAndItsSoundGoOverTheLinkAndBack() {
        val ask = WatchAsk(isRaw = true, language = WritingLanguage.HINDI, seconds = 3.5)
        val out = ByteArrayOutputStream()
        WatchLink.send(ask, sound, out)
        val (got, heard) = WatchLink.receive(ByteArrayInputStream(out.toByteArray()))
        assertEquals(ask, got)
        assertEquals("AUDIO", heard.decodeToString())
    }

    @Test fun eachReplyGoesBack() {
        for (reply in listOf(WatchReply.Text("Hi"), WatchReply.NoKey, WatchReply.Failed("No"))) {
            val out = ByteArrayOutputStream()
            WatchLink.answer(reply, out)
            assertEquals(reply, WatchLink.answerFrom(ByteArrayInputStream(out.toByteArray())))
        }
    }

    @Test fun somethingTooBigIsRefused() {
        val out = ByteArrayOutputStream()
        java.io.DataOutputStream(out).writeInt(Int.MAX_VALUE)
        assertFailsWith<IOException> { WatchLink.receive(ByteArrayInputStream(out.toByteArray())) }
    }
}
