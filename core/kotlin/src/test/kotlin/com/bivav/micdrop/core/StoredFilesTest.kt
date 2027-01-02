package com.bivav.micdrop.core

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class StoredFilesTest {
    private val folder = temporaryFolder()

    @Test fun settings() {
        val store = SettingsStore(folder)
        assertEquals(AppSettings(WritingStyle.BALANCED, "", 120, swipeTyping = true, keepsHistory = true, typesRawLive = false), store.load())
        store.update { it.copy(style = WritingStyle.RAW) }
        SettingsStore(folder).update { it.copy(maxRecordingSeconds = 60) }
        assertEquals(AppSettings(WritingStyle.RAW, maxRecordingSeconds = 60), store.load())
        File(folder, "settings.json").writeText("garbage")
        assertEquals(AppSettings(), store.load())
    }

    /** Files from before the three styles. */
    @Test fun whatWasChosenBeforeTheThreeIsTakenOver() {
        for ((old, style) in listOf(
            "" to WritingStyle.BALANCED, """"cleanupLevel":"LIGHT"""" to WritingStyle.BALANCED, """"cleanupLevel":"POLISHED"""" to WritingStyle.POLISH,
            """"customPrompt":"MINE"""" to WritingStyle.POLISH, """"customPrompt":" ","cleanupLevel":"LIGHT"""" to WritingStyle.BALANCED,
        )) {
            File(folder, "settings.json").writeText("{$old}")
            assertEquals(style, SettingsStore(folder).load().style, old)
        }
        // Balanced beside a prompt of one's own is a choice too, and stays.
        SettingsStore(folder).update { it.copy(style = WritingStyle.BALANCED, customPrompt = "MINE") }
        assertEquals(WritingStyle.BALANCED, SettingsStore(folder).load().style)
    }

    @Test fun theKeysAreThereUntilTheyAreTurnedOff() {
        // A file from before there was a switch.
        File(folder, "settings.json").writeText("""{"swipeTyping":false}""")
        assertEquals(AppSettings(swipeTyping = false, withoutKeys = false), SettingsStore(folder).load())
        SettingsStore(folder).update { it.copy(withoutKeys = true) }
        assertEquals(AppSettings(swipeTyping = false, withoutKeys = true), SettingsStore(folder).load())
    }

    @Test fun itListensByItselfOnlyWhenThatIsTurnedOn() {
        val store = SettingsStore(folder)
        assertFalse(store.load().listensByItself || store.load().whistlePressesReturn)
        store.update { it.copy(listensByItself = true, whistlePressesReturn = true) }
        assertTrue(SettingsStore(folder).load().run { listensByItself && whistlePressesReturn })
    }

    @Test fun aDroppedMicStaysDroppedUntilTheSwitchIsTurnedOff() {
        val store = SettingsStore(folder)
        store.update { it.copy(listensByItself = true) }
        assertFalse(store.isMicDropped)
        store.isMicDropped = true
        store.update { it.copy(swipeTyping = false) }
        assertTrue(SettingsStore(folder).isMicDropped)
        store.update { it.copy(listensByItself = false) }
        store.update { it.copy(listensByItself = true) }
        assertFalse(store.isMicDropped)
        store.isMicDropped = true
        store.isMicDropped = false
        assertFalse(SettingsStore(folder).isMicDropped)
    }

    @Test fun theClipboardIsOffUntilItIsTurnedOn() {
        // A file from before there was one.
        File(folder, "settings.json").writeText("""{"swipeTyping":false}""")
        assertEquals(AppSettings(swipeTyping = false, keepsClipboard = false), SettingsStore(folder).load())
        SettingsStore(folder).update { it.copy(keepsClipboard = true) }
        assertEquals(AppSettings(swipeTyping = false, keepsClipboard = true), SettingsStore(folder).load())
    }

    /** The keyboard and the app both change them, and an older file has neither. */
    @Test fun theLanguageAndTheNamesAreKept() {
        File(folder, "settings.json").writeText("""{"style":"RAW"}""")
        val store = SettingsStore(folder)
        assertEquals(listOf<Any?>(null, emptyList<String>()), store.load().run { listOf(writesIn, names) })
        store.update { it.copy(writesIn = WritingLanguage.ROMANIZED_NEPALI, names = listOf("Lumbini", "Mochi")) }
        assertEquals(AppSettings(WritingStyle.RAW, writesIn = WritingLanguage.ROMANIZED_NEPALI, names = listOf("Lumbini", "Mochi")), SettingsStore(folder).load())
        store.update { it.copy(writesIn = null) }
        assertNull(store.load().writesIn)
    }

    @Test fun learnedWords() {
        val store = LearnedWordsStore(folder)
        repeat(2) { store.learn("timi k gardai ", isComplete = true) }
        assertEquals(2, LearnedWordsStore(folder).load().uses("gardai"))
        store.clear()
        assertEquals(0, store.load().count)
        // Words cleared in the app stay cleared when the keyboard learns the next ones.
        assertEquals(1, store.learn("hello ", isComplete = true).count)
    }

    /** In the Dictionary: the keyboard doesn't learn it again. Only clearing everything forgets that too. */
    @Test fun whatIsDeletedStaysDeleted() {
        val store = LearnedWordsStore(folder)
        store.learn("kasto cha ", isComplete = true)
        assertEquals(0, store.change { it.removing("Kasto") }.uses("kasto"))
        assertEquals(0, LearnedWordsStore(folder).learn("kasto cha ", isComplete = true).uses("kasto"))
        assertEquals(2, store.load().uses("cha"))
        store.allow(listOf("Cha"))
        assertEquals(0, store.learn("kasto cha ", isComplete = true).uses("kasto"))
        store.allow(listOf("Kasto"))
        assertEquals(1, store.learn("kasto cha ", isComplete = true).uses("kasto"))
        store.change { it.removing("kasto") }
        store.clear()
        assertEquals(1, store.learn("kasto ", isComplete = true).uses("kasto"))
    }

    @Test fun whatIsCorrectedStaysCorrected() {
        val store = LearnedWordsStore(folder)
        repeat(2) { store.learn("ashaa", isComplete = true) }
        store.change { it.correcting("ashaa", "AShA") }
        repeat(5) { LearnedWordsStore(folder).learn("k asha ashaa", isComplete = true) }
        assertEquals("AShA", store.load().text("asha"))
        assertEquals(0, store.load().uses("ashaa"))
        // An everyday word is written as it is mostly used, also after another correction.
        store.change { it.correcting("asha", "will") }
        repeat(20) { store.learn("k Will", isComplete = true) }
        assertEquals("Will", store.load().text("will"))
    }

    @Test fun onlyAWordCanBeLearned() {
        assertEquals("O'Neil", LearnedWords.word(" O’Neil "))
        for (typed in listOf("", "  ", "kasto cha", "k4sto", "a@b", "a".repeat(31))) assertNull(LearnedWords.word(typed), typed)
    }

    /** Written before words could be deleted. */
    @Test fun olderLearnedWordsAreRead() {
        File(folder, "learned-words.json").writeText("""{"words":{"cha":{"text":"cha","uses":3,"last":1}},"pairs":{},"messages":1}""")
        assertEquals(3, LearnedWordsStore(folder).load().uses("cha"))
    }

    @Test fun damagedLearnedWordsAreSetAsideUntilTheyAreCleared() {
        val store = LearnedWordsStore(folder)
        File(folder, "learned-words.json").writeText("{\"words\": kasto")
        File(folder, "settings.json").writeText("another's")
        assertEquals(1, store.learn("thik ", isComplete = true).uses("thik"))
        assertEquals("{\"words\": kasto", folder.listFiles()!!.single { it.name.startsWith("learned-words.damaged-") }.readText())
        store.clear()
        assertEquals(listOf("settings.json"), folder.list()!!.toList())
    }

    @Test fun emoji() {
        val store = EmojiHistoryStore(folder)
        assertEquals(EmojiHistory(), store.load())
        store.save(EmojiHistory().withTone(EmojiTone.DARK, "👍").using("👍🏿"))
        assertEquals("👍🏿", store.load().preferred("👍"))
        assertEquals(listOf("👍🏿"), store.load().recents)
        assertNull(store.load().tone("👋"))
    }
}
