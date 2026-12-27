package com.bivav.micdrop

import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.provider.MediaStore
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.bivav.micdrop.app.MainActivity
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.SoundFile
import com.bivav.micdrop.core.generated.Strings
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.junit.Rule

/** A sound file that another app shares. */
class VoiceNoteTest {
    @get:Rule val screen = createEmptyComposeRule()
    private var activity: ActivityScenario<MainActivity>? = null
    private val shared = mutableListOf<Uri>()
    private val note = InstrumentationRegistry.getInstrumentation().context.assets.open("voice-note.opus").use { it.readBytes() }

    @BeforeTest fun clean() {
        PretendOpenAI.reset()
        app.directory.listFiles()?.forEach { it.deleteRecursively() }
        app.vault.save(PretendOpenAI.KEY)
        app.cacheDir.listFiles()?.forEach { it.deleteRecursively() }
    }

    @AfterTest fun close() {
        activity?.close()
        for (each in shared) app.contentResolver.delete(each, null, null)
    }

    /** As another app does: with an address that it can be read from. */
    private fun share(sound: ByteArray) {
        val file = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, "PTT-${System.nanoTime()}.ogg")
            put(MediaStore.MediaColumns.MIME_TYPE, "audio/ogg")
        }
        val address = checkNotNull(app.contentResolver.insert(MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), file))
        shared += address
        checkNotNull(app.contentResolver.openOutputStream(address)).use { it.write(sound) }
        share(address)
    }

    private fun share(address: Uri) {
        activity = ActivityScenario.launch(Intent(app, MainActivity::class.java).setAction(Intent.ACTION_SEND).setType("audio/ogg").putExtra(Intent.EXTRA_STREAM, address))
    }

    private fun waitFor(text: String) = screen.waitUntil(8000) { screen.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty() }

    @Test fun isWrittenDownInHistory() {
        PretendOpenAI.transcript = "um bholi aaija, in Nepali"
        share(note)
        waitFor("um bholi aaija, in Nepali")
        screen.onNodeWithText(Strings.History.copy).assertExists()
        val record = app.history.all().single()
        assertTrue(record.isVoiceNote && record.status == DictationRecord.Status.DONE)
        assertEquals(2.0, record.seconds, 0.1)
        assertEquals(listOf("OggS"), PretendOpenAI.recordings.toList())
        assertTrue(app.cacheDir.listFiles().orEmpty().none { it.name.startsWith("voice-note") }, "A copy is left")

        // Turning the phone doesn't send it again.
        activity!!.recreate()
        waitFor("um bholi aaija, in Nepali")
        assertEquals(1, app.history.all().size)
    }

    @Test fun canBeTriedAgain() {
        PretendOpenAI.isOffline = true
        share(note)
        waitFor(Strings.History.retry)
        PretendOpenAI.isOffline = false
        screen.onNodeWithText(Strings.History.retry).performClick()
        waitFor(PretendOpenAI.transcript)
    }

    @Test fun whatIsNoSoundIsNotKept() {
        share("Dear all".encodeToByteArray())
        waitFor(Strings.History.cannotOpen)
        assertTrue(app.history.all().isEmpty() && PretendOpenAI.recordings.isEmpty())
    }

    @Test fun whatIsTooBigIsNotSent() {
        share(note + ByteArray(SoundFile.MOST_BYTES.toInt()))
        waitFor(Strings.History.tooBig)
        assertTrue(app.history.all().isEmpty() && PretendOpenAI.recordings.isEmpty())
    }

    /** Another app could name one of MicDrop's own files. */
    @Test fun aPathIsNotOpened() {
        val own = File(app.directory, "own.opus").apply { writeBytes(note) }
        share(Uri.fromFile(own))
        waitFor(Strings.History.cannotOpen)
        assertTrue(app.history.all().isEmpty())
    }

    @Test fun withHistoryOffItGoesAfterItWasRead() {
        app.settings.update { it.copy(keepsHistory = false) }
        val sound = File(app.cacheDir, "old.opus").apply { writeBytes(note) }
        val old = app.history.addVoiceNote(sound, "audio/ogg", 2.0, System.currentTimeMillis() - 2 * 3_600_000)
        app.history.update(old.copy(status = DictationRecord.Status.DONE, cleaned = "read"))
        activity = ActivityScenario.launch(MainActivity::class.java)
        screen.waitUntil(8000) { app.history.all().isEmpty() }
    }
}
