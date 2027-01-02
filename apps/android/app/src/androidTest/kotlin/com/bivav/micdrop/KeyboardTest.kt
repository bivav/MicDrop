package com.bivav.micdrop

import android.animation.ValueAnimator
import android.app.UiAutomation
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.SystemClock
import android.provider.UserDictionary
import com.bivav.micdrop.TryActivity.Box
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.LearnedWordsStore
import com.bivav.micdrop.core.LiveSession
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.WritingLanguage
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.keyboard.MicRecorder
import java.io.File
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assume.assumeTrue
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

    /** Android only gives its personal dictionary to keyboards. */
    @Test fun picksATextShortcutOfThePhone() {
        UserDictionary.Words.addWord(app, "On my way to the test", 250, "omwt", null)
        try {
            phone.open(Box.MESSAGE)
            phone.type("omwt")
            phone.tap("On my way to the test")
            phone.assertText("On my way to the test ")
        } finally {
            app.contentResolver.delete(UserDictionary.Words.CONTENT_URI, "${UserDictionary.Words.SHORTCUT} = ?", arrayOf("omwt"))
        }
    }

    @Test fun finishesTheNameOfAContact() {
        contacts.names = listOf("Pasang Kesangmo")
        phone.open(Box.MESSAGE)
        phone.type("kesa")
        assertFalse(phone.shows("Kesangmo"), "a name without a yes")
        contacts.isAllowed = true
        phone.hideKeyboard()
        phone.open(Box.MESSAGE)
        phone.tap("space")
        phone.type("kesa")
        phone.tap("Kesangmo")
        phone.eventually({ "it is “${phone.text(Box.MESSAGE)}”" }) { phone.text(Box.MESSAGE).endsWith(" Kesangmo ") }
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
        phone.dictate(3500)
        phone.assertText("Hello there.")
        assertEquals(listOf(if (MicRecorder.makesOpus) "OggS" else "RIFF"), PretendOpenAI.recordings.toList())
        phone.eventually({ "history: ${phone.history}" }) { phone.history.singleOrNull()?.status == DictationRecord.Status.DONE }
        // Said again as it was, without another recording.
        phone.tap(Strings.Level.raw)
        phone.assertText("so um hello there")
        phone.type("a") // the keys never left
        phone.eventually({ "typed “${phone.text(Box.MESSAGE)}”" }) { phone.text(Box.MESSAGE).startsWith("so um hello there") && phone.text(Box.MESSAGE).endsWith("a") }
    }

    /** Whether it is an order is a rule in Android's own words for patterns, not the computer's that runs the other tests. */
    @Test fun changesTheTextWhenAsked() {
        phone.open(Box.MESSAGE)
        phone.type("kal milte hain")
        fun say(words: String, answer: String) {
            PretendOpenAI.transcript = words
            PretendOpenAI.answer = answer
            phone.dictate(1500)
        }
        say("Um, Mic drop, translate what's written here into English.", """{\"place\":\"replace\",\"text\":\"See you tomorrow.\"}""")
        phone.assertText("See you tomorrow.")
        phone.find(Strings.Voice.dictate)
        say("माइक ड्रॉप, undo", "never asked")
        phone.assertText("Kal milte hain")
        phone.find(Strings.Voice.dictate)
        say("Mike, drop the kids at school", " Mike, drop the kids.")
        phone.assertText("Kal milte hain Mike, drop the kids.")
    }

    /** The second tap comes late, as when the phone is busy. */
    @Test fun aDoubleTapOnTheMicKeepsListening() {
        phone.open(Box.MESSAGE)
        val mic = phone.find(Strings.Voice.dictate)
        val touched = SystemClock.uptimeMillis()
        phone.lateTap(mic, touchedAt = touched)
        phone.find(Strings.Voice.finish)
        SystemClock.sleep(Design.Time.doubleTapMic)
        phone.lateTap(mic, touchedAt = touched + 200)
        SystemClock.sleep(3000)
        assertTrue(phone.isEnabled(Strings.Voice.finish))
        phone.tap(Strings.Voice.finish)
        phone.assertText("Hello there.")
    }

    /** Closed instead of finished: what was said goes to History, and nobody hears Mochi land. */
    @Test fun nothingFallsWhenTheKeyboardIsClosed() {
        assumeTrue("Nothing ever falls with animations off", ValueAnimator.areAnimatorsEnabled())
        phone.open(Box.MESSAGE)
        phone.tap(Strings.Voice.dictate)
        phone.find(Strings.Voice.finish)
        SystemClock.sleep(2500)
        assertTrue(phone.hasMochi, "it isn't there while it listens")
        phone.hideKeyboard()
        SystemClock.sleep(200)
        assertFalse(phone.hasMochi, "it falls")
        phone.eventually({ "history: ${phone.history}" }) { phone.history.singleOrNull()?.status == DictationRecord.Status.DONE }
        assertEquals("", phone.text(Box.MESSAGE))
    }

    /** What phones without Opus use. */
    @Test fun recordsWithoutOpus() = runBlocking {
        phone.open(Box.MESSAGE)
        val file = File(app.directory, "sound.wav")
        val recorder = MicRecorder(app, Dispatchers.IO, usesOpus = false)
        assertEquals("audio/wav", recorder.mimeType(isLive = false))
        val recording = recorder.start(file, null) {}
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
        phone.dictate(3500)
        phone.eventually({ "the other app has “${phone.otherAppText()}”" }) { phone.otherAppText() == "Hello there." }
        assertEquals(listOf(if (MicRecorder.makesOpus) "OggS" else "RIFF"), PretendOpenAI.recordings.toList())
    }

    @Test fun typesWhileItListensAndAfterwards() {
        phone.open(Box.MESSAGE)
        val letter = phone.find("H")
        phone.tap(Strings.Voice.dictate)
        phone.find(Strings.Voice.finish)
        SystemClock.sleep(1500)
        val close = phone.find(Strings.Voice.cancel)
        phone.tap(letter)
        phone.tap(close)
        phone.tap("a")
        phone.assertText("Ha")
    }

    @Test fun keepsADictationWhenTheBoxChanges() {
        phone.open(Box.MESSAGE)
        PretendOpenAI.takes = 1500
        phone.dictate(3500)
        SystemClock.sleep(300)
        phone.open(Box.SEARCH)
        phone.assertStays("", Box.SEARCH, 4000)
        assertEquals("", phone.text(Box.MESSAGE))
        assertEquals("Hello there.", phone.history.single().cleaned)
    }

    @Test fun typesAfterATapInTheSameBox() {
        phone.open(Box.MESSAGE)
        dictateAnd { phone.tapInside(Box.MESSAGE) }
        phone.assertText("Hello there.")
    }

    @Test fun keepsADictationWhenTheBoxOnAPageChanges() {
        phone.openPage()
        dictateAnd { phone.tapOnPage("second") }
        phone.eventually({ "nothing in History" }) { phone.history.singleOrNull()?.cleaned == "Hello there." }
        SystemClock.sleep(1000)
        assertEquals("", phone.textOnPage("first"))
        assertEquals("", phone.textOnPage("second"))
    }

    /** Does [something] while the dictation is written. */
    private fun dictateAnd(something: () -> Unit) {
        PretendOpenAI.takes = 1500
        phone.dictate(3500)
        SystemClock.sleep(500)
        something()
    }

    @Test fun fixesTheMessageAndTakesItBack() {
        phone.open(Box.MESSAGE)
        phone.type("helo thre")
        PretendOpenAI.answer = "Hello there"
        phone.tap(Strings.Strip.more)
        phone.eventually({ "Fix stays off" }) { phone.isEnabled(Strings.Strip.fixSpoken) }
        phone.tap(Strings.Strip.fixSpoken)
        phone.assertText("Hello there")
        phone.eventually({ "Fix never ends" }) { phone.isEnabled(Strings.Strip.more) }
        phone.tap(Strings.Strip.more)
        phone.tap(Strings.Strip.undo)
        phone.assertText("Helo thre")
        phone.tap(Strings.Strip.redo) // the menu stays for the next tap
        phone.assertText("Hello there")
    }

    /** A touch beside the menu only closes it: no key is typed. */
    @Test fun aTouchBesideTheMenuOnlyClosesIt() {
        phone.open(Box.MESSAGE)
        phone.type("hi")
        val letter = phone.find("a")
        phone.tap(Strings.Strip.more)
        phone.find(Strings.Strip.undo)
        phone.tap(letter)
        phone.eventually({ "the menu stays" }) { !phone.shows(Strings.Strip.undo) }
        phone.assertStays("Hi", Box.MESSAGE, 500)
        phone.tap(letter)
        phone.assertText("Hia")
    }

    /** Behind the three dots, a list in the place of the menu. The choice is the one in Settings. */
    @Test fun choosesTheLanguageBehindTheDots() {
        phone.open(Box.MESSAGE)
        phone.tap(Strings.Strip.more)
        phone.eventually({ "it doesn't say what is chosen" }) { phone.stateOf(Strings.Settings.writesIn) == Strings.Settings.spokenLanguage }
        phone.tap(Strings.Settings.writesIn)
        phone.find(WritingLanguage.ENGLISH.title)
        assertFalse(phone.shows(Strings.Strip.undo))
        phone.tap(WritingLanguage.ENGLISH.title)
        phone.eventually({ "it isn't kept" }) { app.settings.load().writesIn == WritingLanguage.ENGLISH }
        phone.eventually({ "the menu stays" }) { !phone.shows(WritingLanguage.ENGLISH.title) }
        phone.tap(Strings.Strip.more)
        phone.find(Strings.Strip.undo)
        phone.eventually({ "it says something else" }) { phone.stateOf(Strings.Settings.writesIn) == WritingLanguage.ENGLISH.title }
    }

    /** The last row behind the three dots. What was typed stays. */
    @Test fun opensTheAppsSettings() {
        phone.open(Box.MESSAGE)
        phone.type("hi")
        phone.tap(Strings.Strip.more)
        assertTrue(phone.find(Strings.Strip.settings).y > phone.find(Strings.Settings.writesIn).y)
        phone.tap(Strings.Strip.settings)
        phone.eventually({ "Settings don't open" }) { phone.appShows(Strings.Settings.longest) }
        phone.shell("input keyevent BACK")
        phone.eventually({ "there is no way back" }) { !phone.appShows(Strings.Settings.longest) }
        phone.assertText("Hi")
    }

    /** Or the last one would be half hidden, and nobody would know that there is more. */
    @Test fun theWholeMenuFitsOverTheKeys() {
        phone.open(Box.MESSAGE)
        val keys = phone.keyboardHeight
        phone.tap(Strings.Strip.more)
        val last = phone.frameOf(Strings.Strip.settings)
        assertTrue(last.height() >= (Design.Size.menuRow - 1) * app.resources.displayMetrics.density, "only ${last.height()} of it can be seen, over keys of $keys")
    }

    @Test fun theStarPolishesWhatWasTyped() {
        phone.open(Box.MESSAGE)
        phone.type("helo thre")
        PretendOpenAI.answer = "Hello there"
        phone.eventually({ "the star stays off" }) { phone.isEnabled(Strings.Strip.rewrite) }
        phone.tap(Strings.Strip.rewrite)
        SystemClock.sleep(Design.Time.doubleTapMic + 100) // sooner, it is the star's own double tap
        phone.tap(Strings.Strip.polish)
        phone.assertText("Hello there")
        phone.tap(Strings.Level.raw)
        phone.assertText("Helo thre")
        phone.tap(Strings.Strip.closeStyles)
        phone.find(Strings.Strip.rewrite)
    }

    /** The pretend OpenAI has no line for words that come while they are said. The recording is used then. */
    @Test fun rawComesFromTheRecordingWhenTheLineBreaks() {
        app.settings.update { it.copy(typesRawLive = true) }
        phone.open(Box.MESSAGE)
        phone.tap(Strings.Voice.dictate, hold = Design.Time.holdForRaw + 300)
        SystemClock.sleep(3500)
        phone.tap(Strings.Voice.finish)
        phone.assertText("so um hello there")
        assertEquals(listOf("RIFF"), PretendOpenAI.recordings.toList())
    }

    @Test fun handsOutTheSoundWhileItRecords() = runBlocking {
        phone.open(Box.MESSAGE)
        val file = File(app.directory, "sound.wav")
        val bytes = java.util.concurrent.atomic.AtomicInteger()
        val recorder = MicRecorder(app, Dispatchers.IO)
        assertEquals("audio/wav", recorder.mimeType(isLive = true))
        val recording = recorder.start(file, { bytes.addAndGet(it.size) }) {}
        delay(1500)
        assertTrue(bytes.get() > LiveSession.RATE, "while it still records: ${bytes.get()}")
        recording.stop()
        assertEquals(file.length() - 44, bytes.get().toLong(), "all that is in the file")
    }

    @Test fun keepsOutOfPasswords() {
        phone.open(Box.PASSWORD)
        phone.type("secretly")
        phone.assertText("secretly", Box.PASSWORD)
        assertTrue(phone.shows(Strings.Message.privateBox))
        assertFalse(phone.isEnabled(Strings.Voice.dictate))
        assertFalse(phone.shows(Strings.Strip.more))
        assertFalse(phone.shows(Strings.Clipboard.title))
        phone.tap(Strings.Key.emoji)
        phone.find(Strings.Emoji.search)
        assertFalse(phone.shows(Strings.Clipboard.title))
        phone.tap(Strings.Key.letters)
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
        // One row taller for the results, and all the keys stay.
        assertHeight(4 * Design.Size.keyRow + Design.Size.strip + Design.Size.keyRow)
        phone.waitForItsPlace()
        phone.find("q")
        phone.type("party")
        phone.tap("🥳")
        phone.assertText("😀🥳")
        phone.tap(Strings.Emoji.closeSearch)
        assertHeight(4 * Design.Size.keyRow + Design.Size.strip)
        phone.waitForItsPlace()
        phone.tap(Strings.Key.delete)
        phone.assertText("😀")
        phone.tap(Strings.Key.letters)
        phone.type("a")
        phone.eventually({ "typed “${phone.text(Box.MESSAGE)}”" }) { phone.text(Box.MESSAGE).endsWith("a", ignoreCase = true) }
    }

    private fun assertHeight(expected: Float) =
        phone.eventually({ "${phone.keyboardHeight} high instead of $expected" }) { abs(phone.keyboardHeight - expected) <= 1 }

    private fun keepCopies() = app.settings.update { it.copy(keepsClipboard = true) }
    private fun assertKept(vararg texts: String) = phone.eventually({ "kept ${keptCopies.clips.map { it.text }}" }) { keptCopies.recent.map { it.text } == texts.toList() }

    /** Android only lets the keyboard in use do this, and says nothing about it to the user. */
    @Test fun keepsWhatAnotherAppCopiesWhileTheKeyboardIsClosed() {
        keepCopies()
        phone.openOtherApp()
        phone.type("hello")
        phone.eventually({ "the other app has “${phone.otherAppText()}”" }) { phone.otherAppText() == "Hello" }
        phone.hideKeyboard()
        phone.copyInOtherApp()
        assertKept("Hello")
        SystemClock.sleep(2000)
        assertEquals(emptyList(), phone.messages.filter { "clipboard" in it })
        // Android would have said so: it does when another app pastes. The one made for tests has nothing that shows messages.
        if (phone.shell("pidof com.android.systemui").isBlank()) return
        phone.copyAndWait("more")
        phone.pasteInOtherApp()
        phone.eventually({ "Android only said ${phone.messages}" }) { phone.messages.any { "clipboard" in it } }
    }

    @Test fun keepsNoSecretsAndNothingUntilItIsTurnedOn() {
        copy("before")
        phone.open(Box.MESSAGE)
        phone.openClipboard()
        phone.find(Strings.Clipboard.off)
        assertTrue(keptCopies.clips.isEmpty())
        phone.tap(Strings.Clipboard.turnOn)
        phone.find("before")
        phone.copyAndWait("hunter2", isSecret = true)
        phone.copyAndWait("after")
        phone.find("after")
        assertKept("after", "before")
        phone.tap(Strings.Clipboard.close)
        phone.find("space")
    }

    @Test fun typesAndChangesWhatWasCopied() {
        keepCopies()
        phone.open(Box.MESSAGE)
        phone.copyAndWait("one two")
        phone.copyAndWait("three")
        phone.openClipboard()
        phone.tap("one two")
        phone.assertText("one two")
        phone.openClipboard()
        phone.tap("three", hold = Design.Time.clipHold + 300)
        phone.tap(Strings.Clipboard.favourite)
        phone.eventually({ "no star" }) { phone.stateOf("three") == Strings.Clipboard.favourite }
        assertNull(phone.stateOf("one two"))
        phone.tap("one two", hold = Design.Time.clipHold + 300)
        phone.tap(Strings.Clipboard.edit)
        phone.find("x")
        phone.waitForItsPlace()
        phone.type("x")
        // Far to the left of the text: the cursor goes to its start.
        phone.tap(phone.leftOf("one twox"))
        phone.type("y")
        phone.find("Yone twox")
        phone.tap(Strings.Clipboard.save)
        assertKept("Yone twox")
        phone.find(Strings.Clipboard.clear)
        phone.waitForItsPlace()
        phone.tap(Strings.Clipboard.clear)
        phone.find(Strings.Clipboard.clearQuestion)
        phone.tap(Strings.Clipboard.clear) // the bin again: nothing is cleared
        phone.eventually({ "the question stays" }) { !phone.shows(Strings.Clipboard.clearQuestion) }
        assertKept("Yone twox")
        phone.tap("Yone twox", hold = Design.Time.clipHold + 300)
        phone.tap(Strings.Clipboard.delete)
        assertKept()
        assertEquals(listOf("three"), keptCopies.favourites.map { it.text })
        phone.assertText("one two")
        phone.tap(Strings.Clipboard.close)
        phone.find("space")
    }

    @Test fun theBinClearsAfterAsking() {
        keepCopies()
        phone.open(Box.MESSAGE)
        phone.copyAndWait("one two")
        phone.copyAndWait("three")
        phone.openClipboard()
        phone.tap("three", hold = Design.Time.clipHold + 300)
        phone.tap(Strings.Clipboard.favourite)
        phone.eventually({ "no star" }) { phone.stateOf("three") == Strings.Clipboard.favourite }
        phone.tap(Strings.Clipboard.clear)
        phone.tapInMenu(Strings.Clipboard.clear)
        assertKept()
        phone.eventually({ "it is still there" }) { !phone.shows("one two") }
        assertEquals(listOf("three"), keptCopies.favourites.map { it.text })
    }

    /** The name says which one it is. Only the text is typed. */
    @Test fun typesATextWithAName() {
        app.clipStore.change(1) { it.saving("12 Lake Road\nPokhara", "Home address", System.currentTimeMillis()) }
        phone.open(Box.MESSAGE)
        phone.openClipboard()
        phone.tap("Home address, 12 Lake Road\nPokhara")
        phone.assertText("12 Lake Road\nPokhara")
    }

    /** "Mic drop, …" finds it by what it is. When that isn't clear, the panel opens and a tap picks. */
    @Test fun typesASavedTextWhenAsked() {
        app.clipStore.change(1) { it.saving("12 Lake Road\nPokhara", "", System.currentTimeMillis()).saving("+977 1 555 0142", "Mum", System.currentTimeMillis()) }
        phone.open(Box.MESSAGE)
        phone.type("i live at")
        PretendOpenAI.transcript = "Mic drop, enter my home address."
        PretendOpenAI.answer = "never asked"
        phone.dictate(1500)
        phone.assertText("I live at 12 Lake Road\nPokhara")
        phone.find(Strings.Voice.dictate)
        PretendOpenAI.transcript = "Mic drop, type my phone number"
        phone.dictate(1500)
        phone.tap("Mum, +977 1 555 0142")
        phone.assertText("I live at 12 Lake Road\nPokhara +977 1 555 0142")
    }

    /** All the keys stay, and the keyboard is one row taller. */
    @Test fun growsWhileEditing() {
        keepCopies()
        phone.open(Box.MESSAGE)
        phone.copyAndWait("one")
        val before = phone.keyboardHeight
        phone.openClipboard()
        phone.tap("one", hold = Design.Time.clipHold + 300)
        phone.tap(Strings.Clipboard.edit)
        phone.find("q")
        phone.eventually({ "from $before to ${phone.keyboardHeight}" }) { abs(phone.keyboardHeight - before - Design.Size.keyRow) <= 1 }
        phone.waitForItsPlace()
        // An emoji goes into the text, too.
        phone.tap(Strings.Key.emoji)
        phone.tap("😀")
        phone.tap(Strings.Key.letters)
        phone.find("one😀")
        phone.tap(Strings.Clipboard.cancel)
        phone.eventually({ "still ${phone.keyboardHeight}" }) { abs(phone.keyboardHeight - before) <= 1 }
        assertKept("one")
        assertEquals("", phone.text(Box.MESSAGE))
    }

    /** A line that is cut off is hard to read. */
    @Test fun showsWholeLinesWhileEditing() {
        val text = List(8) { "Line $it with नेपाली 👍🏽" }.joinToString("\n")
        keepCopies()
        phone.open(Box.MESSAGE)
        phone.copyAndWait(text)
        phone.openClipboard()
        phone.tap(text, hold = Design.Time.clipHold + 300)
        phone.tap(Strings.Clipboard.edit)
        phone.find("x")
        phone.waitForItsPlace()
        phone.eventually({ "at the end it shows ${phone.linesInEditor()}" }) { phone.linesInEditor() == 6..7 }
        phone.tap(phone.leftOf(text))
        phone.type("x")
        phone.eventually({ "after a tap it shows ${phone.linesInEditor()}" }) { phone.linesInEditor() == 6..7 }
        phone.tap(Strings.Key.returnKey)
        phone.tap(Strings.Key.returnKey)
        phone.eventually({ "shows ${phone.linesInEditor()}" }) { phone.linesInEditor() == 7..8 }
    }

    @Test fun worksOnItsSide() {
        phone.open(Box.MESSAGE)
        phone.type("one ")
        phone.turn(UiAutomation.ROTATION_FREEZE_90)
        phone.open(Box.SEARCH)
        phone.type("two")
        phone.assertText("two", Box.SEARCH)
        phone.tap(Strings.Key.emoji)
        phone.openClipboard()
        phone.tap(Strings.Clipboard.turnOn)
        phone.copyAndWait("copied")
        phone.tap("copied", hold = Design.Time.clipHold + 300)
        phone.tap(Strings.Clipboard.edit)
        phone.find("x")
        phone.waitForItsPlace()
        phone.type("xx")
        phone.find("copiedxx")
        // Turning the phone keeps what was typed.
        phone.turn(UiAutomation.ROTATION_FREEZE_0)
        phone.find("copiedxx")
        phone.tap(Strings.Clipboard.cancel)
        phone.find(Strings.Clipboard.close)
        phone.waitForItsPlace()
        phone.tap(Strings.Clipboard.close)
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
