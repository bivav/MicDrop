package com.bivav.micdrop

import android.media.AudioManager
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.PowerManager
import android.os.SystemClock
import com.bivav.micdrop.TryActivity.Box
import com.bivav.micdrop.core.LiveSession
import com.bivav.micdrop.core.MadeSounds
import com.bivav.micdrop.core.WavFile
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.keyboard.MicRecorder
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assume.assumeTrue
import org.junit.Rule

/** The keyboard listens by itself on a real Android, with its microphone and its own ear. What there is to hear is made with numbers. */
class ListeningOnPhoneTest {
    @get:Rule val phone = Phone()
    private val audio = app.getSystemService(AudioManager::class.java)
    private val isMicOn get() = audio.activeRecordingConfigurations.isNotEmpty()

    @BeforeTest fun turnOn() {
        app.settings.update { it.copy(style = WritingStyle.RAW, listensByItself = true, whistlePressesReturn = true) }
        PretendOpenAI.transcript = "hello there"
    }

    @AfterTest fun wakeUp() {
        phone.shell("input keyevent WAKEUP")
        phone.shell("wm dismiss-keyguard")
    }

    private fun micIs(isOn: Boolean, why: String) = phone.eventually({ "$why: the microphone is ${if (isMicOn) "on" else "off"}" }) { isMicOn == isOn }

    private fun says(voice: DoubleArray) {
        Room.play(voice)
        phone.find(Strings.Voice.cancel)
        phone.eventually({ "it is still written" }, within = 15_000) { !phone.shows(Strings.Voice.cancel) }
    }

    @Test fun aVoiceIsWrittenAndAWhistlePressesReturn() {
        phone.countSearches()
        phone.open(Box.SEARCH)
        phone.find(Strings.Voice.finish)
        SystemClock.sleep(2000)
        assertTrue(phone.history.isEmpty() && PretendOpenAI.recordings.isEmpty(), "Nobody talks, so nothing is kept or sent")
        says(MadeSounds.voice(2.0))
        phone.assertText("hello there", Box.SEARCH)
        assertEquals(listOf(if (MicRecorder.makesOpus) "OggS" else "RIFF"), PretendOpenAI.recordings.toList())
        assertEquals(0, phone.searches.get())
        Room.play(MadeSounds.whistle(0.7))
        phone.eventually({ "the whistle does nothing" }) { phone.searches.get() == 1 }
        SystemClock.sleep(1000)
        assertEquals(1, phone.searches.get())
        phone.find(Strings.Voice.finish)
        phone.tap(Strings.Voice.finish)
        micIs(false, "the user dropped it")
        phone.open(Box.MESSAGE)
        SystemClock.sleep(1500)
        assertTrue(!isMicOn && app.settings.isMicDropped, "It stays away in every box")
        phone.tap(Strings.Voice.dictate)
        micIs(true, "called back")
    }

    @Test fun theMicrophoneIsOnlyOnWhereItIsWanted() {
        phone.open(Box.MESSAGE)
        micIs(true, "a box to write in")
        for (box in listOf(Box.PASSWORD, Box.NUMBER, Box.PRIVATE)) {
            phone.open(box, key = Strings.Key.delete)
            micIs(false, "$box")
            phone.open(Box.MESSAGE)
            micIs(true, "after $box")
        }
        phone.hideKeyboard()
        micIs(false, "the keyboard is closed")
    }

    @Test fun aSentMessageMakesRoomForTheNext() {
        phone.open(Box.MESSAGE)
        phone.find(Strings.Voice.finish)
        phone.type("hi")
        phone.find(Strings.Voice.dictate)
        phone.assertText("Hi")
        SystemClock.sleep(600)
        phone.empty(Box.MESSAGE)
        phone.find(Strings.Voice.finish)
        says(MadeSounds.voice(1.5))
        phone.assertText("hello there")
    }

    /** A voice message, say. With two that record, Android lets only one of them hear something. */
    @Test fun whoeverRecordsGetsTheMicrophone() = runBlocking {
        phone.open(Box.MESSAGE)
        phone.find(Strings.Voice.finish)
        micIs(true, "a box to write in")
        val other = MicRecorder(app, Dispatchers.IO).start(File(app.directory, "other"), null) {}
        try {
            phone.find(Strings.Voice.dictate)
            phone.eventually({ "both have it" }) { audio.activeRecordingConfigurations.size == 1 }
        } finally {
            other.stop()
        }
    }

    @Test fun nobodyListensInTheDark() {
        phone.open(Box.MESSAGE)
        micIs(true, "a box to write in")
        phone.shell("input keyevent SLEEP")
        val power = app.getSystemService(PowerManager::class.java)
        phone.eventually({ "the screen stays on" }) { !power.isInteractive }
        micIs(false, "the screen is dark")
    }

    @Test fun makesWhatWasSaidSmaller() {
        assumeTrue("This phone can't make Opus", MicRecorder.makesOpus)
        val wav = File(app.directory, "said.wav")
        WavFile(wav, LiveSession.RATE).use { it.write(MadeSounds.bytes(MadeSounds.voice(3.0))) }
        val small = File(app.directory, "said.ogg")
        assertEquals("audio/ogg", MicRecorder(app, Dispatchers.IO).shrink(wav, small))
        assertTrue(small.length() in 1000..wav.length() / 5, "${small.length()} of ${wav.length()}")
        MediaExtractor().run {
            setDataSource(small.path)
            val seconds = getTrackFormat(0).getLong(MediaFormat.KEY_DURATION) / 1e6
            release()
            assertTrue(seconds in 2.9..3.2, "$seconds s")
        }
        wav.writeText("no sound")
        MicRecorder(app, Dispatchers.IO).shrink(wav, small) // whatever it says, it comes back
    }
}
