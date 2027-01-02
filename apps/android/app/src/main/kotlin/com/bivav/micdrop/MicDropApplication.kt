package com.bivav.micdrop

import android.app.Application
import android.graphics.Paint
import android.icu.text.Transliterator
import com.bivav.micdrop.app.AppModel
import com.bivav.micdrop.core.ClipboardStore
import com.bivav.micdrop.core.DictationPipeline
import com.bivav.micdrop.core.EmojiCategory
import com.bivav.micdrop.core.EnglishLetters
import com.bivav.micdrop.core.HistoryStore
import com.bivav.micdrop.core.LearnedWordsStore
import com.bivav.micdrop.core.OpenAIClient
import com.bivav.micdrop.core.SettingsStore
import com.bivav.micdrop.core.SwipeWords
import com.bivav.micdrop.core.WatchWriting
import com.bivav.micdrop.keyboard.KeyboardController
import com.bivav.micdrop.keyboard.PhoneClipboard
import java.io.File
import java.io.FileInputStream
import java.nio.channels.FileChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope
import okhttp3.OkHttpClient

/** What the keyboard and the app share. They run in one process. */
open class MicDropApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        // Only for a letter that is neither English nor Devanagari. Made then, not at the start.
        val letters by lazy { Transliterator.getInstance("Any-Latin; NFD; [:Nonspacing Mark:] Remove; NFC") }
        EnglishLetters.otherScripts = { text -> synchronized(letters) { letters.transliterate(text) } }
    }

    /** For work that must not stop when a screen or the keyboard closes. */
    val scope: CoroutineScope = MainScope()
    open val vault by lazy { KeyVault(directory) }
    open val client by lazy { OpenAIClient(OkHttpClient()) { vault.read() } }

    /** Never backed up: the key and what was copied. */
    open val directory: File get() = noBackupFilesDir

    /** Part of the phone's backups: what was said, learned and set. */
    open val kept: File by lazy { Kept.folder(old = directory, new = File(filesDir, Kept.FOLDER)) }
    val history by lazy { HistoryStore(File(kept, KeyboardController.HISTORY_FOLDER)) }
    val settings by lazy { SettingsStore(kept) }
    val learnedWords by lazy { LearnedWordsStore(kept) }

    /** What MicDrop on the watch says is written here, as a dictation on the phone: [WatchListener]. */
    val watchWriting by lazy { WatchWriting(history, settings, { DictationPipeline(client, history, it) }, hasKey = { vault.hasKey }) }

    open val contactNames by lazy { ContactNames(this, getSharedPreferences("contacts", MODE_PRIVATE)) }

    val clipStore by lazy { ClipboardStore(directory) }
    val clipboard: PhoneClipboard by lazy { AndroidClipboard(this) }

    val model by lazy { AppModel(this) }

    /** Mapped into memory, not read: it costs no memory of its own. */
    val words: SwipeWords by lazy {
        assets.openFd("swipe-words.bin").use { file ->
            FileInputStream(file.fileDescriptor).use {
                checkNotNull(SwipeWords.read(it.channel.map(FileChannel.MapMode.READ_ONLY, file.startOffset, file.length)))
            }
        }
    }

    /** The emoji this phone can draw. An older Android doesn't know the newest ones. Takes a moment the first time. */
    val emoji: Set<String> by lazy {
        val paint = Paint()
        EmojiCategory.entries.flatMap { it.emoji }.filterTo(HashSet()) { paint.hasGlyph(it) }
    }
}
