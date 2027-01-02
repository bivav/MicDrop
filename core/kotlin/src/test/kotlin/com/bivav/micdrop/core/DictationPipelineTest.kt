package com.bivav.micdrop.core

import com.bivav.micdrop.core.DictationRecord.Status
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

    /** The speech model writes English words in Nepali letters as well, and no rule knows how all of them are spelled. */
    @Test fun rawIsSpelledByTheAIWhenItWasHeardInOtherLetters() {
        val heard = "म त यो किबोर्डलाई आज रिडिजाइन गर्दै छु।"
        val typed = "ma ta yo keyboard lai aaja redesign gardai chu"
        said(heard)
        openAI.chat = FakeOpenAI.answer("रिडिजाइन = redesign")
        val id = begin(rawMode = true)
        assertEquals(PipelineOutcome.Insert(typed), process(id))
        assertContains(openAI.seen.last().body, "You find the English words")
        assertEquals(listOf<Any?>(Status.DONE, heard, typed), stored(id).run { listOf(status, raw, cleaned) })
        // Only English words are taken from it, never another message, and without an answer it is typed all the same
        for (answer in listOf("Sure!", "Namaskar, ke cha halkhabar?", "")) {
            openAI.chat = FakeOpenAI.answer(answer)
            assertEquals(PipelineOutcome.Insert("ma ta yo keyboard lai aaja ridijaina gardai chu"), process(begin(rawMode = true)))
        }
        // Nothing is asked when the rules know every word
        said("मामु दर्शन, के छ हालखबर?")
        openAI.chat = FakeOpenAI.answer("Namaskar, ke cha halkhabar?")
        assertEquals(PipelineOutcome.Insert("mamu darshan k cha halkhabar?"), process(begin(rawMode = true)))
    }

    /** As people text. What was heard keeps its signs, for History and for Balanced and Polish afterwards. */
    @Test fun rawHasGapsInsteadOfCommasAndFullStops() {
        said("La la, ma aauchu. Traffic thiyo.")
        openAI.chat = FakeOpenAI.answer("OK, I'm coming. There was traffic.")
        for ((writesIn, typed) in listOf(null to "La la ma aauchu.. Traffic thiyo..", WritingLanguage.ENGLISH to "OK I'm coming.. There was traffic..")) {
            val id = begin(rawMode = true)
            assertEquals(PipelineOutcome.Insert(typed), process(id, AppSettings(writesIn = writesIn)))
            assertEquals("La la, ma aauchu. Traffic thiyo." to typed, stored(id).raw to stored(id).cleaned)
        }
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

    /** While OpenAI spells it, nobody else takes the dictation over, and one that is cancelled then never comes back. */
    @Test fun whileRawIsSpelledTheDictationIsKept() = runBlocking {
        val open = CountDownLatch(1)
        openAI.chatGate = open
        said("रिडिजाइन छ")
        openAI.chat = FakeOpenAI.answer("रिडिजाइन = redesign")
        val id = begin(rawMode = true)
        val work = launch(Dispatchers.IO) { pipeline().process(id) }
        assertTrue(openAI.chatting.await(10, TimeUnit.SECONDS))
        assertEquals("रिडिजाइन छ", stored(id).raw)
        assertTrue(stored(id).isLeased(now))
        assertTrue(store.recoverable(now).isEmpty())
        store.delete(id)
        work.cancelAndJoin()
        open.countDown()
        assertTrue(store.all().isEmpty())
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

    private val written = mapOf(
        WritingLanguage.ENGLISH to "I don't feel like going to the office today.", WritingLanguage.HINGLISH to "Aaj office jaane ka mann nahi hai.",
        WritingLanguage.HINDI to "आज office जाने का मन नहीं है।", WritingLanguage.NEPALI to "आज office जान मन छैन।",
        WritingLanguage.ROMANIZED_NEPALI to "Aaja office jana man chaina.", WritingLanguage.PUNJABI to "ਅੱਜ office ਜਾਣ ਦਾ ਮਨ ਨਹੀਂ ਹੈ।",
        WritingLanguage.KANNADA to "ಇವತ್ತು office ಗೆ ಹೋಗೋಕೆ ಮನಸ್ಸಿಲ್ಲ.", WritingLanguage.JAPANESE to "今日は会社に行く気分じゃないな。",
    )

    /** Whatever language is spoken, it is written in the chosen one, and History keeps what was said. Raw too. */
    @Test fun alwaysInOneLanguage() {
        val words = "malai aaja office jana man chaina"
        assertEquals(WritingLanguage.entries.toSet(), written.keys)
        for ((language, text) in written) {
            val settings = AppSettings(writesIn = language)
            for (isRaw in listOf(false, true)) {
                said(words)
                openAI.chat = FakeOpenAI.answer(text)
                val id = begin(isRaw)
                val typed = if (isRaw) RawText.write(text) else text
                assertEquals(PipelineOutcome.Insert(typed), process(id, settings))
                assertEquals(listOf<Any?>(Status.DONE, words, typed), stored(id).run { listOf(status, raw, cleaned) })
                assertContains(openAI.seen.last().body, "Output language: ${language.title.uppercase()},")
                assertEquals(isRaw, "Editing level: RAW" in openAI.seen.last().body)
                // OpenAI can't be asked: the words go in as they were said, and it can be tried again in History, without the sound
                openAI.chat = FakeOpenAI.answer("")
                val failed = begin(isRaw)
                assertEquals(PipelineOutcome.Insert(words), process(failed, settings))
                assertEquals(Status.RAW_ONLY, stored(failed).status)
                openAI.seen.clear()
                openAI.chat = FakeOpenAI.answer(text)
                assertEquals(PipelineOutcome.Insert(typed), process(failed, settings))
                assertEquals(listOf(FakeOpenAI.CHAT), openAI.seen.map { it.path })
            }
        }
    }

    /** "… in Nepali" is for this one dictation, and Raw writes it by rules as ever. */
    @Test fun whatWasAskedForComesBeforeTheLanguage() {
        val settings = AppSettings(writesIn = WritingLanguage.KANNADA)
        said("k cha bro in Nepali")
        process(begin(), settings)
        assertContains(openAI.seen.last().body, "NEPALI in Devanagari")
        said("मलाई भोलि phone गर है in Nepali")
        openAI.seen.clear()
        assertEquals(PipelineOutcome.Insert("मलाई भोलि phone गर है"), process(begin(rawMode = true), settings))
        assertEquals(1, openAI.seen.size)
        said("k cha bro in English")
        process(begin(rawMode = true), settings)
        assertContains(openAI.seen.last().body, "Output language: ENGLISH,")
    }

    /** Raw has no clean-up, so there the speech model alone has to know the names. */
    @Test fun theNamesGoWithEveryRequest() {
        val settings = AppSettings(names = listOf("Lumbini"))
        process(begin(), settings)
        assertEquals(listOf(true, false), openAI.seen.map { "keywords" in it.body })
        assertContains(openAI.seen.last().body, "often says these names")
        assertContains(openAI.seen.last().body, ": Lumbini.")
        openAI.seen.clear()
        process(begin(rawMode = true), settings)
        assertTrue("keywords" in openAI.seen.single().body)
    }

    /** Whoever always writes in one language can speak any other. */
    @Test fun theLanguagesToExpectGoWithTheSpokenLanguage() {
        for (writesIn in listOf(null, WritingLanguage.JAPANESE)) {
            openAI.seen.clear()
            process(begin(), AppSettings(writesIn = writesIn))
            assertEquals(writesIn == null, "languages[]" in openAI.seen.first().body)
        }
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

    private val order = "Mic drop, make this formal"

    /** What is in the box isn't known here, so whoever has it carries the order out. Until then only its words are kept. */
    @Test fun anOrderIsNotWritten() = runBlocking {
        said(order)
        val id = begin()
        assertEquals(PipelineOutcome.Order(Trigger.Call(sentence = order)), pipeline().process(id, takesOrders = true))
        assertEquals(listOf(FakeOpenAI.TRANSCRIBE), openAI.seen.map { it.path })
        assertEquals(listOf<Any?>(Status.RAW_ONLY, order, null, null), stored(id).run { listOf(status, raw, cleaned, processingUntil) })
        assertTrue(store.recoverable(now).isEmpty())
        // The same for Raw, and for what was heard while it was said
        assertEquals(PipelineOutcome.Order(Trigger.Call(sentence = order)), pipeline().process(begin(rawMode = true), heard = order, takesOrders = true))
        assertEquals(1, openAI.seen.size)
    }

    /** "Mic drop" was all that was said before, so this is the order. A sentence that only ends with it is written. */
    @Test fun theOrderComesNext() = runBlocking {
        said("Make this formal")
        assertEquals(PipelineOutcome.Order(Trigger.Call.after("Make this formal")), pipeline().process(begin(), takesOrders = true, isCalled = true))
        said("He won the debate, mic drop.")
        openAI.chat = FakeOpenAI.answer("He won the debate, mic drop.")
        assertEquals(PipelineOutcome.Insert("He won the debate, mic drop."), pipeline().process(begin(), takesOrders = true))
    }

    /** The speech model knows the name, or it writes "make drop". Where no order is taken, as in History, it isn't told. */
    @Test fun theNameIsListenedForWhereOrdersAreTaken() = runBlocking {
        process(begin())
        assertFalse(Trigger.NAME in openAI.seen.first().body)
        openAI.seen.clear()
        pipeline().process(begin(), takesOrders = true)
        assertContains(openAI.seen.first().body, Trigger.NAME)
    }

    /** "I'll be late. Mic drop, send it": the words are written as a dictation is, and never lost when that fails. */
    @Test fun wordsBeforeAnOrderAreWritten() = runBlocking {
        openAI.chat = FakeOpenAI.answer("I'll be late.")
        assertEquals("I'll be late.", pipeline().written("um i'll be late", isRaw = false))
        openAI.seen.clear()
        assertEquals("um i'll be late", pipeline().written("um i'll be late", isRaw = true))
        assertTrue(openAI.seen.isEmpty())
        openAI.chat = FakeOpenAI.refusal(500)
        assertEquals("um i'll be late", pipeline().written("um i'll be late", isRaw = false))
    }

    /** "Mic drop is a nice keyboard": it is written after all, without being sent as sound once more. */
    @Test fun whatIsNoOrderAfterAllIsWritten() = runBlocking {
        said("Mic drop is a nice keyboard")
        openAI.chat = FakeOpenAI.answer("Mic Drop is a nice keyboard.")
        val id = begin()
        assertIs<PipelineOutcome.Order>(pipeline().process(id, takesOrders = true))
        assertEquals(PipelineOutcome.Insert("Mic Drop is a nice keyboard."), pipeline().process(id))
        assertEquals(listOf(FakeOpenAI.TRANSCRIBE, FakeOpenAI.CHAT), openAI.seen.map { it.path })
        assertEquals(Status.DONE, stored(id).status)
    }

    /** In History there is no text it could be about. */
    @Test fun withoutABoxAnOrderIsOnlyWords() {
        said(order)
        assertEquals(PipelineOutcome.Insert("Hey, yeah."), process(begin()))
        said("Mike, drop the kids at school")
        assertEquals(PipelineOutcome.Insert("Hey, yeah."), runBlocking { pipeline().process(begin(), takesOrders = true) })
    }

    @Test fun aRewriteIsAskedForWithItsOwnPrompt() = runBlocking {
        openAI.chat = FakeOpenAI.answer("Meeting at 5.")
        assertEquals("Meeting at 5.", openAI.client().rewrite("the meeting is at 5", Rewrite.POLISH, isSpoken = true))
        assertContains(openAI.seen.single().body, """<text>\nthe meeting is at 5\n</text>""")
        assertContains(openAI.seen.single().body, "They press a button again and again")
        assertContains(openAI.seen.single().body, "said aloud")
    }
}
