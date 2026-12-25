package com.bivav.micdrop

import android.os.SystemClock
import android.app.UiAutomation
import android.media.MediaExtractor
import android.media.MediaFormat
import com.bivav.micdrop.TryActivity.Box
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.LearnedWordsStore
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.keyboard.MicRecorder
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Rule

/** The real keyboard in a real app on a real Android, with its microphone. Only OpenAI is pretended. */
class KeyboardTest {
    @get:Rule val phone = Phone()

    @Test fun typesWithACapitalAndDeletesWhileHeld() {
        phone.open(Box.MESSAGE)
        phone.type("hello  wow")
        phone.assertText("Hello. Wow")
        phone.tap(Strings.Key.delete, hold = 2500)
        phone.assertText("")
    }

    @Test fun picksASuggestion() {
        phone.open(Box.MESSAGE)
        phone.type("tomorr")
        phone.tap("Tomorrow")
        phone.assertText("Tomorrow ")
    }

    @Test fun swipesWords() {
        phone.open(Box.MESSAGE)
        phone.swipe("hello")
        phone.eventually({ "swiped “${phone.text(Box.MESSAGE)}”" }) { phone.text(Box.MESSAGE).trim() == "Hello" }
        phone.swipe("world")
        phone.eventually({ "swiped “${phone.text(Box.MESSAGE)}”" }) { phone.text(Box.MESSAGE).trim() == "Hello world" }
    }

    @Test fun dictatesWithTheMicrophone() {
        phone.open(Box.MESSAGE)
        phone.tap(Strings.Voice.dictate)
        SystemClock.sleep(3500)
        phone.tap(Strings.Voice.finish)
        phone.assertText("Hello there.")
        assertEquals(listOf(if (MicRecorder.makesOpus) "OggS" else "RIFF"), PretendOpenAI.recordings.toList())
        phone.eventually({ "history: ${phone.history}" }) { phone.history.singleOrNull()?.status == DictationRecord.Status.DONE }
        // Said again as it was, without another recording.
        phone.tap(Strings.Level.raw)
        phone.assertText("so um hello there")
        phone.tap(Strings.Voice.showKeyboard)
        phone.type("a")
        phone.eventually({ "typed “${phone.text(Box.MESSAGE)}”" }) { phone.text(Box.MESSAGE).startsWith("so um hello there") && phone.text(Box.MESSAGE).endsWith("a") }
    }

    /** The mic and ✓ are in the same place. The second tap comes late, as when the phone is busy opening the voice screen. */
    @Test fun aDoubleTapOnTheMicKeepsListening() {
        phone.open(Box.MESSAGE)
        val mic = phone.find(Strings.Voice.dictate)
        val touched = SystemClock.uptimeMillis()
        phone.lateTap(mic, touchedAt = touched)
        phone.eventually({ "it doesn't listen" }) { phone.isEnabled(Strings.Voice.finish) }
        SystemClock.sleep(Design.Time.doubleTapMic)
        phone.lateTap(mic, touchedAt = touched + 200)
        SystemClock.sleep(3000)
        assertTrue(phone.isEnabled(Strings.Voice.finish))
        phone.tap(Strings.Voice.finish)
        phone.assertText("Hello there.")
    }

    /** What phones without Opus use. */
    @Test fun recordsWithoutOpus() = runBlocking {
        phone.open(Box.MESSAGE)
        val file = File(app.directory, "sound.wav")
        val recorder = MicRecorder(app, Dispatchers.IO, usesOpus = false)
        assertEquals("audio/wav", recorder.mimeType)
        val recording = recorder.start(file) {}
        delay(1500)
        fun seconds() = MediaExtractor().run {
            setDataSource(file.path)
            assertEquals(1, trackCount)
            (getTrackFormat(0).getLong(MediaFormat.KEY_DURATION) / 1e6).also { release() }
        }
        assertTrue(seconds() > 0.5, "usable while it still records")
        recording.stop()
        recording.stop() // does nothing
        assertTrue(seconds() in 1.0..3.0, "${seconds()} s")
    }

    /** Android decides for each app whether it may hear anything. */
    @Test fun dictatesIntoAnotherApp() {
        phone.openOtherApp()
        phone.tap(Strings.Voice.dictate)
        SystemClock.sleep(3500)
        phone.tap(Strings.Voice.finish)
        phone.eventually({ "the other app has “${phone.otherAppText()}”" }) { phone.otherAppText() == "Hello there." }
        assertEquals(listOf(if (MicRecorder.makesOpus) "OggS" else "RIFF"), PretendOpenAI.recordings.toList())
    }

    @Test fun typesAtOnceAfterTheVoiceScreen() {
        phone.open(Box.MESSAGE)
        val letter = phone.find("H")
        phone.tap(Strings.Voice.dictate)
        SystemClock.sleep(1500)
        val close = phone.find(Strings.Voice.cancel)
        phone.tap(close)
        phone.tap(letter) // while the voice screen still fades away
        phone.assertText("H")
    }

    @Test fun keepsADictationWhenTheBoxChanges() {
        phone.open(Box.MESSAGE)
        PretendOpenAI.takes = 1500
        phone.tap(Strings.Voice.dictate)
        SystemClock.sleep(3500)
        phone.tap(Strings.Voice.finish)
        SystemClock.sleep(300)
        phone.open(Box.SEARCH)
        phone.assertStays("", Box.SEARCH, 4000)
        assertEquals("", phone.text(Box.MESSAGE))
        assertEquals("Hello there.", phone.history.single().cleaned)
    }

    @Test fun fixesTheMessageAndTakesItBack() {
        phone.open(Box.MESSAGE)
        phone.type("helo thre")
        PretendOpenAI.answer = "Hello there"
        phone.eventually({ "Fix stays off" }) { phone.isEnabled(Strings.Strip.fixSpoken) }
        phone.tap(Strings.Strip.fixSpoken)
        phone.assertText("Hello there")
        phone.tap(Strings.Strip.undo)
        phone.assertText("Helo thre")
    }

    @Test fun keepsOutOfPasswords() {
        phone.open(Box.PASSWORD)
        phone.type("secretly")
        phone.assertText("secretly", Box.PASSWORD)
        assertTrue(phone.shows(Strings.Message.privateBox))
        assertFalse(phone.isEnabled(Strings.Voice.dictate))
        phone.open(Box.MESSAGE)
        SystemClock.sleep(500)
        assertEquals(0, LearnedWordsStore(app.directory).load().count)
    }

    @Test fun findsAnEmoji() {
        phone.open(Box.MESSAGE)
        phone.tap(Strings.Key.emoji)
        phone.tap("😀")
        phone.assertText("😀")
        phone.tap(Strings.Emoji.search)
        phone.type("party")
        phone.tap("🥳")
        phone.assertText("😀🥳")
        phone.tap(Strings.Emoji.closeSearch)
        phone.tap(Strings.Key.delete)
        phone.assertText("😀")
        phone.tap(Strings.Key.letters)
        phone.type("a")
        phone.eventually({ "typed “${phone.text(Box.MESSAGE)}”" }) { phone.text(Box.MESSAGE).endsWith("a", ignoreCase = true) }
    }

    @Test fun worksOnItsSide() {
        phone.open(Box.MESSAGE)
        phone.type("one ")
        phone.turn(UiAutomation.ROTATION_FREEZE_90)
        phone.open(Box.SEARCH)
        phone.type("two")
        phone.assertText("two", Box.SEARCH)
        phone.turn(UiAutomation.ROTATION_FREEZE_0)
        phone.open(Box.EMAIL)
        phone.type("three")
        phone.assertText("three", Box.EMAIL)
    }

    @Test fun typesWhereAppsTellNothing() {
        phone.open(Box.NO_TYPE)
        phone.type("game")
        phone.assertText("game", Box.NO_TYPE)
        phone.tap(Strings.Key.delete)
        phone.assertText("gam", Box.NO_TYPE)
    }
}
