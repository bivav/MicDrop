package com.bivav.micdrop

import android.animation.ValueAnimator
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.SystemClock
import android.provider.MediaStore
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.bivav.micdrop.TryActivity.Box
import com.bivav.micdrop.app.MainActivity
import com.bivav.micdrop.app.ShareActivity
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.SoundFile
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import java.io.File
import kotlin.math.abs
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue
import org.junit.Rule

/** A sound file that another app shares, read above the keys. */
class VoiceNoteTest {
    @get:Rule val phone = Phone()
    private val shared = mutableListOf<Uri>()
    private val note = InstrumentationRegistry.getInstrumentation().context.assets.open("voice-note.opus").use { it.readBytes() }

    @BeforeTest fun clean() {
        app.cacheDir.listFiles()?.forEach { it.deleteRecursively() }
    }

    @AfterTest fun deleteSounds() {
        for (each in shared) app.contentResolver.delete(each, null, null)
    }

    /** [more]: so many empty bytes after it. An old phone has no memory for all of them at once. */
    private fun address(sound: ByteArray, more: Long = 0): Uri {
        val file = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, "PTT-${System.nanoTime()}.ogg")
            put(MediaStore.MediaColumns.MIME_TYPE, "audio/ogg")
        }
        val address = checkNotNull(app.contentResolver.insert(MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), file))
        shared += address
        checkNotNull(app.contentResolver.openOutputStream(address)).use { output ->
            output.write(sound)
            val part = ByteArray(64 * 1024)
            for (i in 0..more / part.size) if (more > 0) output.write(part)
        }
        return address
    }

    /** As another app does, and waits for what MicDrop says. */
    private fun share(vararg sounds: Uri, says: String = Strings.VoiceNote.saved) {
        phone.messages.clear()
        val message = Intent(app, ShareActivity::class.java).setType("audio/ogg")
        if (sounds.size == 1) message.setAction(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, sounds.single())
        else message.setAction(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, arrayListOf(*sounds))
        phone.start(message)
        phone.eventually({ "it only said ${phone.messages}" }) { phone.messages.any { says in it } }
        phone.eventually({ "the other app isn't there again" }) { phone.isInFront }
    }

    /** What the share menu asks Android. */
    @Test fun otherAppsOfferMicDropForSound() {
        for (action in listOf(Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE)) {
            val found = app.packageManager.queryIntentActivities(Intent(action).setType("audio/ogg").setPackage(app.packageName), 0)
            assertEquals(listOf(ShareActivity::class.java.name), found.map { it.activityInfo.name })
        }
    }

    @Test fun isReadAboveTheKeysWhileTheAnswerIsTyped() {
        PretendOpenAI.transcript = "um bholi aaija, in Nepali"
        phone.open(Box.MESSAGE)
        val before = phone.keyboardHeight
        phone.hideKeyboard()
        share(address(note))
        assertEquals(emptyList(), PretendOpenAI.recordings.toList(), "What takes the file asks OpenAI nothing")
        assertTrue(app.cacheDir.listFiles().orEmpty().none { it.name.startsWith("voice-note") }, "A copy is left")
        phone.open(Box.MESSAGE)
        phone.find("um bholi aaija, in Nepali")
        assertEquals(listOf("OggS"), PretendOpenAI.recordings.toList())
        val record = app.history.all().single()
        assertTrue(record.isVoiceNote && record.status == DictationRecord.Status.DONE)
        assertEquals(2.0, record.seconds, 0.1)

        // The keyboard is taller for it, and the keys below work.
        assertTrue(phone.keyboardHeight > before + Design.Size.touchTarget, "from $before to ${phone.keyboardHeight}")
        phone.waitForItsPlace()
        phone.type("ok")
        phone.assertText("Ok")
        assertTrue(phone.shows("um bholi aaija, in Nepali"))

        phone.tap(Strings.VoiceNote.close)
        phone.eventually({ "still ${phone.keyboardHeight}" }) { abs(phone.keyboardHeight - before) <= 1 }
        assertFalse(phone.shows("um bholi aaija, in Nepali"))
        phone.waitForItsPlace()
        phone.type("a")
        phone.eventually({ "typed “${phone.text(Box.MESSAGE)}”" }) { phone.text(Box.MESSAGE).endsWith("a") }
    }

    @Test fun theAnswerCanBeSaid() {
        PretendOpenAI.transcript = "bholi aaija"
        share(address(note))
        phone.open(Box.MESSAGE)
        phone.find("bholi aaija")
        phone.waitForItsPlace()
        phone.tap(Strings.Voice.dictate)
        SystemClock.sleep(2500)
        assertTrue(phone.shows("bholi aaija"))
        if (ValueAnimator.areAnimatorsEnabled()) assertEquals(0.0, phone.missedByMochi(), 5.0, "Mochi lands beside the lowest keys")
        phone.tap(Strings.Voice.finish)
        phone.assertText("Hello there.")
        assertTrue(phone.shows("bholi aaija"))
    }

    @Test fun canBeTriedAgain() {
        PretendOpenAI.isOffline = true
        share(address(note), address(note))
        phone.open(Box.MESSAGE)
        phone.find(Strings.VoiceNote.several)
        phone.find(Strings.History.retry)
        PretendOpenAI.isOffline = false
        phone.waitForItsPlace()
        phone.tap(Strings.History.retry)
        phone.find("${PretendOpenAI.transcript}\n\n${PretendOpenAI.transcript}")
    }

    @Test fun leavesRoomOnItsSide() {
        PretendOpenAI.transcript = "bholi aaija na ".repeat(60).trim()
        share(address(note))
        phone.turn(android.app.UiAutomation.ROTATION_FREEZE_90)
        phone.open(Box.MESSAGE)
        phone.find(PretendOpenAI.transcript)
        phone.waitForItsPlace()
        val screen = app.resources.displayMetrics.run { minOf(widthPixels, heightPixels) / density }
        assertTrue(phone.keyboardHeight < screen * 0.85f, "${phone.keyboardHeight} of $screen")
        phone.type("ok")
        phone.assertText("Ok")
    }

    @Test fun whatIsNoSoundIsNotKept() {
        share(address("Dear all".encodeToByteArray()), says = Strings.VoiceNote.cannotRead)
        assertTrue(app.history.all().isEmpty() && PretendOpenAI.recordings.isEmpty())
    }

    @Test fun whatIsTooBigIsNotKept() {
        share(address(note, more = SoundFile.MOST_BYTES), says = Strings.VoiceNote.tooBig)
        assertTrue(app.history.all().isEmpty() && PretendOpenAI.recordings.isEmpty())
    }

    /** Another app could name one of MicDrop's own files. */
    @Test fun aPathIsNotOpened() {
        val own = File(app.directory, "own.opus").apply { writeBytes(note) }
        android.os.StrictMode.setVmPolicy(android.os.StrictMode.VmPolicy.LAX) // an app of today couldn't even send it
        share(Uri.fromFile(own), says = Strings.VoiceNote.cannotRead)
        assertTrue(app.history.all().isEmpty())
    }

    /** The app writes it down too, when it is opened before the keyboard. */
    @Test fun theAppWritesItDownToo() {
        share(address(note))
        ActivityScenario.launch(MainActivity::class.java).use {
            phone.eventually({ "${app.history.all().map { it.status }}" }) { app.history.all().single().status == DictationRecord.Status.DONE }
        }
        assertNotEquals("", app.history.all().single().cleaned)
    }

    @Test fun withHistoryOffItGoesAfterItWasRead() {
        app.settings.update { it.copy(keepsHistory = false) }
        val sound = File(app.cacheDir, "old.opus").apply { writeBytes(note) }
        val old = app.history.addVoiceNote(sound, "audio/ogg", 2.0, System.currentTimeMillis() - 2 * 3_600_000)
        app.history.update(old.copy(status = DictationRecord.Status.DONE, cleaned = "read"))
        ActivityScenario.launch(MainActivity::class.java).use {
            phone.eventually({ "it is still there" }) { app.history.all().isEmpty() }
        }
    }
}
