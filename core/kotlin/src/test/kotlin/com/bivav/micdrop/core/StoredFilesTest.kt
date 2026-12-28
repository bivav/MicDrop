package com.bivav.micdrop.core

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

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
