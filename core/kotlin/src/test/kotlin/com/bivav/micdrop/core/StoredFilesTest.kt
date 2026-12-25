package com.bivav.micdrop.core

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class StoredFilesTest {
    private val folder = temporaryFolder()

    @Test fun settings() {
        val store = SettingsStore(folder)
        assertEquals(AppSettings(CleanupLevel.BALANCED, "", 120, swipeTyping = true), store.load())
        store.update { it.copy(cleanupLevel = CleanupLevel.LIGHT) }
        SettingsStore(folder).update { it.copy(maxRecordingSeconds = 60) }
        assertEquals(AppSettings(CleanupLevel.LIGHT, maxRecordingSeconds = 60), store.load())
        File(folder, "settings.json").writeText("garbage")
        assertEquals(AppSettings(), store.load())
    }

    @Test fun theClipboardIsOffUntilItIsTurnedOn() {
        // A file from before there was one.
        File(folder, "settings.json").writeText("""{"swipeTyping":false}""")
        assertEquals(AppSettings(swipeTyping = false, keepsClipboard = false), SettingsStore(folder).load())
        SettingsStore(folder).update { it.copy(keepsClipboard = true) }
        assertEquals(AppSettings(swipeTyping = false, keepsClipboard = true), SettingsStore(folder).load())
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

    @Test fun emoji() {
        val store = EmojiHistoryStore(folder)
        assertEquals(EmojiHistory(), store.load())
        store.save(EmojiHistory().withTone(EmojiTone.DARK, "👍").using("👍🏿"))
        assertEquals("👍🏿", store.load().preferred("👍"))
        assertEquals(listOf("👍🏿"), store.load().recents)
        assertNull(store.load().tone("👋"))
    }
}
