package com.bivav.micdrop

import androidx.activity.compose.setContent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotFocused
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeLeft
import androidx.test.core.app.ActivityScenario
import com.bivav.micdrop.app.AppModel
import com.bivav.micdrop.app.HomeScreen
import com.bivav.micdrop.app.MainActivity
import com.bivav.micdrop.app.MicDropTheme
import com.bivav.micdrop.app.PhoneSettings
import com.bivav.micdrop.core.ApiKeyFormat
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.LearnedWordsStore
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Strings
import java.io.File
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import org.junit.Rule

/** The app's own screens. */
class AppTest {
    @get:Rule val screen = createEmptyComposeRule()
    private var activity: ActivityScenario<MainActivity>? = null

    @BeforeTest fun clean() {
        PretendOpenAI.reset()
        app.vault.delete()
        app.directory.listFiles()?.forEach { it.deleteRecursively() }
    }

    @AfterTest fun close() {
        activity?.close()
    }

    private fun open() {
        activity = ActivityScenario.launch(MainActivity::class.java)
    }

    private fun openKey() {
        screen.onNodeWithText(Strings.Settings.title).performClick()
        waitForButton(Strings.Setup.addKey)
        screen.onNodeWithText(Strings.Setup.addKey).performClick()
    }

    private fun waitForNamed(name: String) =
        screen.waitUntil(6000) { screen.onAllNodes(hasContentDescription(name)).fetchSemanticsNodes().isNotEmpty() }

    private fun waitFor(text: String) = screen.waitUntil(6000) { screen.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty() }

    /** One that is there and can be pressed. */
    private fun waitForButton(text: String) =
        screen.waitUntil(6000) { screen.onAllNodes(hasText(text) and isEnabled()).fetchSemanticsNodes().isNotEmpty() }

    private fun scrollTo(text: String) {
        screen.onNode(hasScrollToNodeAction()).performScrollToNode(hasText(text))
    }

    private fun waitWhile(isTrue: () -> Boolean) = screen.waitUntil(6000) { !isTrue() }

    @Test fun refusesWhatIsNoKey() {
        open()
        openKey()
        screen.onNodeWithText(Strings.KeyEntry.save).assertIsNotEnabled()
        screen.onNodeWithContentDescription(Strings.KeyEntry.field).performTextInput("nonsense")
        screen.onNodeWithText(Strings.KeyEntry.save).performClick()
        waitFor(Strings.KeyEntry.wrongFormat)
        assertFalse(app.vault.hasKey)
    }

    @Test fun checksAGoodKeyWithOpenAI() {
        open()
        openKey()
        screen.onNodeWithContentDescription(Strings.KeyEntry.field).performTextInput(PretendOpenAI.KEY)
        screen.onNodeWithText(Strings.KeyEntry.save).performClick()
        waitFor(Strings.KeyEntry.works)
        assertEquals(PretendOpenAI.KEY, app.vault.read())
        waitFor(ApiKeyFormat.masked(PretendOpenAI.KEY))
        assertTrue(screen.onAllNodesWithText(PretendOpenAI.KEY, substring = true).fetchSemanticsNodes().isEmpty(), "the whole key is on the screen")
        screen.onNodeWithText(Strings.Settings.key).performClick()
        screen.onNodeWithText(Strings.KeyEntry.delete).performClick()
        waitFor(Strings.KeyEntry.deleteQuestion)
        assertTrue(app.vault.hasKey)
        screen.onNodeWithText(Strings.KeyEntry.delete).performClick()
        waitFor(Strings.KeyEntry.deleted)
        assertFalse(app.vault.hasKey)
    }

    @Test fun changesSettings() {
        open()
        screen.onNodeWithText(Strings.Settings.title).performClick()
        screen.onNodeWithText(Strings.Settings.longest).performClick()
        screen.onNodeWithText(Strings.Settings.halfMinute).performClick()
        screen.onNodeWithText(Strings.Settings.swipeSwitch).performClick()
        waitWhile { app.settings.load().run { maxRecordingSeconds != 30 || swipeTyping } }
        scrollTo(Strings.Settings.liveRawSwitch)
        screen.onNodeWithText(Strings.Settings.liveRawSwitch).performClick()
        waitWhile { !app.settings.load().typesRawLive }
        scrollTo(Strings.History.keep)
        screen.onNodeWithText(Strings.History.keep).performClick()
        waitWhile { app.settings.load().keepsHistory }
        screen.onNode(hasScrollToNodeAction()).performScrollToNode(hasContentDescription(Strings.Settings.ownWords))
        screen.onNodeWithContentDescription(Strings.Settings.ownWords).performTextInput("Write like a pirate")
        waitWhile { app.settings.load().customPrompt != "Write like a pirate" }
        screen.onNodeWithContentDescription(Strings.Settings.ownWords).performTextClearance()
        waitWhile { app.settings.load().hasCustomPrompt }
    }

    /** Letters typed fast, or a slider that follows the finger. */
    @Test fun savesTheLastOfManyChanges() {
        val model = AppModel(app)
        screen.runOnUiThread { for (i in 1..200) model.change { it.copy(customPrompt = "$i") } }
        waitWhile { app.settings.load().customPrompt != "200" }
        Thread.sleep(500) // nothing older comes after it
        assertEquals("200", app.settings.load().customPrompt)
    }

    @Test fun turnsTheClipboardOnAndClearsIt() {
        open()
        copy("copied before")
        screen.onNodeWithText(Strings.Settings.title).performClick()
        scrollTo(Strings.Settings.clipboardSwitch)
        assertTrue(keptCopies.clips.isEmpty())
        screen.onNodeWithText(Strings.Settings.clipboardSwitch).performClick()
        waitWhile { keptCopies.recent.map { it.text } != listOf("copied before") }
        assertTrue(app.settings.load().keepsClipboard)
        app.clipStore.change(1) { it.adding("a favourite", 1).run { withFavourite(clips.last().id, true, 1) } }
        clear(Strings.Settings.clearClipboard, Strings.Clipboard.clearQuestion)
        waitWhile { keptCopies.clips.map { it.text } != listOf("a favourite") }
        scrollTo(Strings.Settings.clipboardSwitch)
        // Off again: what is there stays, and nothing new comes.
        screen.onNodeWithText(Strings.Settings.clipboardSwitch).performClick()
        waitWhile { app.settings.load().keepsClipboard }
        assertEquals(listOf("a favourite"), keptCopies.clips.map { it.text })
    }

    /** At the end of Settings, after a question. */
    private fun clear(what: String, question: String) {
        scrollTo(what)
        screen.onNodeWithText(what).performClick()
        waitFor(question)
        screen.onNodeWithText(Strings.Settings.clear).performClick()
    }

    @Test fun clearsWhatIsKept() {
        LearnedWordsStore(app.directory).learn("timi k gardai", isComplete = true)
        remember("First message", DictationRecord.Status.DONE)
        open()
        screen.onNodeWithText(Strings.Settings.title).performClick()
        scrollTo(Strings.Settings.clearLearned)
        screen.onNodeWithText(Strings.Settings.clearLearned).performClick()
        waitFor(Strings.Settings.clearLearnedQuestion)
        screen.onNodeWithText(Strings.KeyEntry.cancel).performClick()
        assertEquals(3, LearnedWordsStore(app.directory).load().count)
        clear(Strings.Settings.clearLearned, Strings.Settings.clearLearnedQuestion)
        waitWhile { LearnedWordsStore(app.directory).load().count != 0 }
        assertEquals(1, app.history.all().size)
        clear(Strings.Settings.clearHistory, Strings.History.clearQuestion)
        waitWhile { app.history.all().isNotEmpty() }
    }

    private fun remember(text: String?, status: DictationRecord.Status): DictationRecord {
        val now = System.currentTimeMillis()
        val record = app.history.begin("audio/ogg", rawMode = false, now = now)
            .copy(seconds = 3.0, raw = text, cleaned = text, status = status, lastError = if (text == null) "No connection" else null)
        app.history.audioFile(record.id).writeBytes(ByteArray(4000))
        app.history.update(record)
        return record
    }

    /** It opens where it is, with what was heard below it. */
    @Test fun showsAndDeletesHistory() {
        val first = remember("First message", DictationRecord.Status.DONE)
        app.history.update(first.copy(raw = "um first message"))
        remember("Second message", DictationRecord.Status.DONE)
        open()
        screen.onNodeWithText(Strings.History.title).performClick()
        waitFor("First message")
        screen.onNodeWithText("um first message").assertDoesNotExist()
        screen.onNodeWithText("First message").performClick()
        waitFor(Strings.History.youSaid)
        screen.onNodeWithText("um first message").assertExists()
        screen.onNodeWithText("Second message").assertExists()
        screen.onNodeWithText("First message").performClick()
        waitWhile { screen.onAllNodesWithText("um first message").fetchSemanticsNodes().isNotEmpty() }
        screen.onNodeWithText("First message").performTouchInput { longClick() }
        waitForButton(Strings.History.deleteSwipe)
        screen.onNodeWithText(Strings.History.deleteSwipe).performClick()
        waitWhile { app.history.all().map { it.cleaned } != listOf("Second message") }
        screen.onNodeWithContentDescription(Strings.History.more).performClick()
        waitForButton(Strings.Settings.clearHistory)
        screen.onNodeWithText(Strings.Settings.clearHistory).performClick()
        waitForButton(Strings.Settings.clear)
        screen.onNodeWithText(Strings.Settings.clear).performClick()
        waitFor(Strings.History.empty)
        assertTrue(app.history.all().isEmpty())
    }

    @Test fun aSwipeShowsWhatCanBeDone() {
        remember("First message", DictationRecord.Status.DONE)
        remember("Second message", DictationRecord.Status.DONE)
        open()
        screen.onNodeWithText(Strings.History.title).performClick()
        waitFor("First message")
        screen.onNodeWithContentDescription(Strings.History.copy).assertDoesNotExist()
        screen.onNodeWithText("First message").performTouchInput { swipeLeft() }
        waitForNamed(Strings.History.copy)
        screen.onNodeWithContentDescription(Strings.History.share).assertExists()
        screen.onNodeWithContentDescription(Strings.History.copy).performClick()
        waitFor(Strings.History.copied)
        waitWhile { screen.onAllNodesWithText(Strings.History.copied).fetchSemanticsNodes().isNotEmpty() }
        // Another one that is swiped closes it.
        screen.onNodeWithText("First message").performTouchInput { swipeLeft() }
        waitForNamed(Strings.History.deleteSwipe)
        screen.onNodeWithText("Second message").performTouchInput { swipeLeft() }
        waitWhile { screen.onAllNodes(hasContentDescription(Strings.History.deleteSwipe)).fetchSemanticsNodes().size != 1 }
        screen.onNodeWithContentDescription(Strings.History.deleteSwipe).performClick()
        waitWhile { app.history.all().map { it.cleaned } != listOf("First message") }
    }

    /** Swiped, gone from the page and back: it is closed again, and a tap opens it as always. */
    @Test fun aSwipedOneThatLeftThePageIsClosed() {
        val first = remember("First message", DictationRecord.Status.DONE)
        app.history.update(first.copy(raw = "um first message"))
        remember("Second message", DictationRecord.Status.DONE)
        open()
        screen.onNodeWithText(Strings.History.title).performClick()
        waitFor("First message")
        screen.onNodeWithText("First message").performTouchInput { swipeLeft() }
        waitForNamed(Strings.History.deleteSwipe)
        val field = screen.onNodeWithContentDescription(Strings.History.search)
        field.performTextInput("second")
        waitWhile { screen.onAllNodesWithText("First message").fetchSemanticsNodes().isNotEmpty() }
        field.performTextClearance()
        waitFor("First message")
        screen.onNodeWithText("First message").performClick()
        waitFor(Strings.History.youSaid)
    }

    /** Someone else's words don't stand between what was said here. */
    @Test fun showsVoiceNotesApart() {
        remember("My message", DictationRecord.Status.DONE)
        val note = remember("Their words", DictationRecord.Status.DONE)
        app.history.update(note.copy(isVoiceNote = true, raw = "um their words"))
        open()
        screen.onNodeWithText(Strings.History.title).performClick()
        waitFor("My message")
        assertEquals(0, screen.onAllNodesWithText("Their words").fetchSemanticsNodes().size)
        screen.onNodeWithText(Strings.VoiceNote.several).performClick()
        waitFor("Their words")
        assertEquals(0, screen.onAllNodesWithText("My message").fetchSemanticsNodes().size)
        screen.onNodeWithText("Their words").performClick()
        waitFor(Strings.History.copy)
        assertEquals(0, screen.onAllNodesWithText(Strings.History.youSaid).fetchSemanticsNodes().size)
    }

    @Test fun findsWhatWasSaid() {
        remember("First message", DictationRecord.Status.DONE)
        remember("Second message", DictationRecord.Status.DONE)
        open()
        screen.onNodeWithText(Strings.History.title).performClick()
        waitFor("First message")
        screen.onNodeWithContentDescription(Strings.History.search).performTextInput("second")
        waitWhile { screen.onAllNodesWithText("First message").fetchSemanticsNodes().isNotEmpty() }
        screen.onNodeWithText("Second message").assertExists()
        screen.onNodeWithContentDescription(Strings.History.search).performTextInput(" zebra")
        waitFor(Strings.History.notFound("second zebra"))
    }

    @Test fun turnsHistoryOffAndOn() {
        open()
        screen.onNodeWithText(Strings.History.title).performClick()
        waitFor(Strings.History.empty)
        screen.onNodeWithContentDescription(Strings.History.more).performClick()
        waitForButton(Strings.History.keep)
        screen.onNodeWithText(Strings.History.keep).performClick()
        waitFor(Strings.History.off)
        waitWhile { app.settings.load().keepsHistory }
        screen.onNodeWithText(Strings.History.turnOn).performClick()
        waitFor(Strings.History.empty)
        waitWhile { !app.settings.load().keepsHistory }
    }

    private val done = AppModel.Setup(isTurnedOn = true, isChosen = true, hasMicrophone = true, key = "sk-…")

    private fun show(setup: () -> AppModel.Setup, phone: PhoneSettings = PhoneSettings({}, {}, {}), enterKey: () -> Unit = {}) {
        var style by mutableStateOf(WritingStyle.BALANCED)
        activity!!.onActivity { it.setContent { MicDropTheme { HomeScreen(setup(), style, { chosen -> style = chosen }, phone, enterKey = enterKey) } } }
    }

    /** What each style makes of one sentence. Choosing it there is the setting itself. */
    @Test fun choosesHowItWritesOnTheFirstPage() {
        open()
        show({ done })
        waitForNamed(Strings.Home.exampleBalanced)
        for ((next, example) in listOf(WritingStyle.POLISH to Strings.Home.examplePolish, WritingStyle.RAW to Strings.Home.exampleSaid)) {
            screen.onNodeWithText(next.title).performClick()
            waitForNamed(example)
            screen.onNodeWithText(next.summary).assertExists()
            screen.onNodeWithText(next.title).assertIsSelected()
        }
        screen.onNodeWithContentDescription(Strings.Home.mochi).performClick() // it falls and gets up again
        Thread.sleep(2500)
        screen.onNodeWithContentDescription(Strings.Home.mochi).assertExists()
    }

    /** One thing at a time, with one button for it, until all is done. */
    @Test fun asksForOneThingAfterTheOther() {
        open()
        var setup by mutableStateOf(AppModel.Setup())
        var pressed = ""
        show({ setup }, PhoneSettings({ pressed = "keyboard" }, { pressed = "choose" }, { pressed = "microphone" })) { pressed = "key" }
        fun next(title: String, text: String, button: String, does: String) {
            waitFor(text)
            assertTrue(screen.onAllNodesWithText(title).fetchSemanticsNodes().isNotEmpty())
            screen.onNode(hasText(button) and hasClickAction()).performClick()
            assertEquals(does, pressed)
        }
        next(Strings.Setup.keyboardTitle, Strings.Setup.keyboardText, Strings.Setup.openSettings, "keyboard")
        setup = AppModel.Setup(isTurnedOn = true)
        next(Strings.Setup.chooseKeyboard, Strings.Setup.chooseKeyboardHint, Strings.Setup.chooseKeyboard, "choose")
        setup = AppModel.Setup(isTurnedOn = true, isChosen = true)
        next(Strings.Setup.microphone, Strings.Setup.microphoneText, Strings.Setup.microphone, "microphone")
        setup = AppModel.Setup(isTurnedOn = true, isChosen = true, isMicrophoneBlocked = true)
        next(Strings.Setup.microphone, Strings.Setup.microphoneOffText, Strings.Setup.openSettings, "microphone")
        setup = AppModel.Setup(isTurnedOn = true, isChosen = true, hasMicrophone = true)
        next(Strings.Setup.keyTitle, Strings.Setup.keyText, Strings.Setup.addKey, "key")
        setup = AppModel.Setup(isTurnedOn = true, isChosen = true, hasMicrophone = true, key = "sk-…", keyProblem = Strings.KeyEntry.noCredit)
        next(Strings.Setup.keyTitle, Strings.KeyEntry.noCredit, Strings.Setup.addKey, "key")
        setup = done
        waitForNamed(Strings.Home.tryField)
    }

    /** With the keyboard open little of the page is left. The field stays in view, and the keyboard can be closed again. */
    @Test fun theFieldCanBeLeftAgain() {
        open()
        show({ done })
        waitForNamed(Strings.Home.tryField)
        screen.onNodeWithContentDescription(Strings.Home.tryField).performClick()
        waitForNamed(Strings.Home.hideKeyboard)
        screen.onNodeWithContentDescription(Strings.Home.tryField).assertIsDisplayed()
        screen.onNodeWithContentDescription(Strings.Home.hideKeyboard).performClick()
        waitWhile { screen.onAllNodes(hasContentDescription(Strings.Home.hideKeyboard)).fetchSemanticsNodes().isNotEmpty() }
        screen.onNodeWithContentDescription(Strings.Home.tryField).assertIsNotFocused()
        waitForNamed(Strings.Home.exampleBalanced)
    }

    /** Else setup looks done, until a dictation fails. */
    @Test fun saysWhatIsWrongWithTheSavedKey() {
        app.vault.save(PretendOpenAI.KEY)
        File(app.directory, "key-refusal").writeText("noCredit")
        PretendOpenAI.isOffline = true
        open()
        screen.onNodeWithText(Strings.Settings.title).performClick()
        waitFor(Strings.KeyEntry.noCredit)
    }

    @Test fun triesAFailedDictationAgain() {
        app.vault.save(PretendOpenAI.KEY)
        PretendOpenAI.isOffline = true
        remember(null, DictationRecord.Status.TRANSCRIBE_FAILED)
        open()
        screen.onNodeWithText(Strings.History.title).performClick()
        waitFor(Strings.History.failedWhy("No connection"))
        screen.onNodeWithText(Strings.History.failedWhy("No connection")).performClick()
        PretendOpenAI.isOffline = false
        waitFor(Strings.History.retry)
        screen.onNodeWithText(Strings.History.retry).performClick()
        waitFor("Hello there.")
    }
}
