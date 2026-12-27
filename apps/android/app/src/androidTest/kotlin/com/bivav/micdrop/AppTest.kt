package com.bivav.micdrop

import androidx.activity.compose.setContent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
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
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.test.core.app.ActivityScenario
import com.bivav.micdrop.app.AppModel
import com.bivav.micdrop.app.HomeScreen
import com.bivav.micdrop.app.MainActivity
import com.bivav.micdrop.app.MicDropTheme
import com.bivav.micdrop.app.PhoneSettings
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.LearnedWordsStore
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Strings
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
        waitFor(Strings.Setup.key)
        screen.onNodeWithText(Strings.Setup.key).performClick()
        screen.onNodeWithText(Strings.KeyEntry.save).assertIsNotEnabled()
        screen.onNodeWithContentDescription(Strings.KeyEntry.field).performTextInput("nonsense")
        screen.onNodeWithText(Strings.KeyEntry.save).performClick()
        waitFor(Strings.KeyEntry.wrongFormat)
        assertFalse(app.vault.hasKey)
    }

    @Test fun checksAGoodKeyWithOpenAI() {
        open()
        waitFor(Strings.Setup.key)
        screen.onNodeWithText(Strings.Setup.key).performClick()
        screen.onNodeWithContentDescription(Strings.KeyEntry.field).performTextInput(PretendOpenAI.KEY)
        screen.onNodeWithText(Strings.KeyEntry.save).performClick()
        waitFor(Strings.KeyEntry.works)
        assertEquals(PretendOpenAI.KEY, app.vault.read())
        assertTrue(screen.onAllNodesWithText(PretendOpenAI.KEY, substring = true).fetchSemanticsNodes().isEmpty(), "the whole key is on the screen")
        screen.onNodeWithText(Strings.KeyEntry.delete).performClick()
        waitFor(Strings.KeyEntry.deleted)
        assertFalse(app.vault.hasKey)
    }

    @Test fun changesSettings() {
        open()
        screen.onNodeWithText(Strings.Settings.title).performClick()
        screen.onNodeWithText(Strings.Settings.seconds(30)).performClick()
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
        waitForButton(Strings.Settings.clear)
        screen.onNodeWithText(Strings.Settings.clear).performScrollTo().performClick()
        waitWhile { screen.onAllNodesWithText("Write like a pirate").fetchSemanticsNodes().isNotEmpty() } // the tap arrived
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
        scrollTo(Strings.Settings.clearClipboard)
        screen.onNodeWithText(Strings.Settings.clearClipboard).assertIsNotEnabled()
        assertTrue(keptCopies.clips.isEmpty())
        screen.onNodeWithText(Strings.Settings.clipboardSwitch).performScrollTo().performClick()
        waitWhile { keptCopies.recent.map { it.text } != listOf("copied before") }
        assertTrue(app.settings.load().keepsClipboard)
        app.clipStore.change(1) { it.adding("a favourite", 1).run { withFavourite(clips.last().id, true, 1) } }
        waitForButton(Strings.Settings.clearClipboard)
        screen.onNodeWithText(Strings.Settings.clearClipboard).performScrollTo().performClick()
        waitFor(Strings.Clipboard.clearQuestion)
        screen.onNodeWithText(Strings.Clipboard.clear).performClick()
        waitWhile { keptCopies.clips.map { it.text } != listOf("a favourite") }
        // Off again: what is there stays, and nothing new comes.
        screen.onNodeWithText(Strings.Settings.clipboardSwitch).performClick()
        waitWhile { app.settings.load().keepsClipboard }
        assertEquals(listOf("a favourite"), keptCopies.clips.map { it.text })
    }

    @Test fun clearsLearnedWords() {
        LearnedWordsStore(app.directory).learn("timi k gardai", isComplete = true)
        open()
        screen.onNodeWithText(Strings.Settings.title).performClick()
        screen.onNode(hasScrollToNodeAction()).performScrollToNode(hasText(Strings.Settings.clearLearned))
        waitFor(Strings.Settings.wordsLearned(3))
        screen.onNodeWithText(Strings.Settings.clearLearned).performScrollTo().performClick()
        waitFor(Strings.Settings.clearLearnedQuestion)
        screen.onNodeWithText(Strings.KeyEntry.cancel).performClick()
        assertEquals(3, LearnedWordsStore(app.directory).load().count)
        screen.onNodeWithText(Strings.Settings.clearLearned).performClick()
        waitFor(Strings.Settings.clearLearnedQuestion)
        screen.onAllNodesWithText(Strings.Settings.clearLearned)[1].performClick()
        waitFor(Strings.Settings.wordsLearned(0))
        assertEquals(0, LearnedWordsStore(app.directory).load().count)
    }

    private fun remember(text: String?, status: DictationRecord.Status): DictationRecord {
        val now = System.currentTimeMillis()
        val record = app.history.begin("audio/ogg", rawMode = false, now = now)
            .copy(seconds = 3.0, raw = text, cleaned = text, status = status, lastError = if (text == null) "No connection" else null)
        app.history.audioFile(record.id).writeBytes(ByteArray(4000))
        app.history.update(record)
        return record
    }

    @Test fun showsAndDeletesHistory() {
        remember("First message", DictationRecord.Status.DONE)
        remember("Second message", DictationRecord.Status.DONE)
        open()
        screen.onNodeWithText(Strings.History.title).performClick()
        waitFor("First message")
        screen.onNodeWithText("First message").performClick()
        waitFor(Strings.History.detail)
        screen.onNodeWithContentDescription(Strings.App.back).performClick()
        screen.onNode(hasText("First message")).performTouchInput { longClick() }
        waitForButton(Strings.History.deleteOne)
        screen.onNodeWithText(Strings.History.deleteOne).performClick()
        waitWhile { app.history.all().size != 1 }
        screen.onNodeWithContentDescription(Strings.History.more).performClick()
        waitForButton(Strings.History.clear)
        screen.onNodeWithText(Strings.History.clear).performClick()
        waitForButton(Strings.History.deleteAll)
        screen.onNodeWithText(Strings.History.deleteAll).performClick()
        waitFor(Strings.History.empty)
        assertTrue(app.history.all().isEmpty())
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

    /** What each style makes of one sentence. Choosing it there is the setting itself. */
    @Test fun choosesHowItWritesOnTheFirstPage() {
        open()
        val done = AppModel.Setup(isTurnedOn = true, isChosen = true, hasMicrophone = true, key = "sk-…")
        var style by mutableStateOf(WritingStyle.BALANCED)
        activity!!.onActivity { it.setContent { MicDropTheme { HomeScreen(done, style, { chosen -> style = chosen }, PhoneSettings({}, {}, {})) {} } } }
        waitFor(Strings.Home.exampleBalanced)
        for ((next, example) in listOf(WritingStyle.POLISH to Strings.Home.examplePolish, WritingStyle.RAW to Strings.Home.exampleSaid)) {
            screen.onNodeWithText(next.title).performClick()
            waitFor(example)
            screen.onNodeWithText(next.summary).assertExists()
            assertEquals(next, style)
        }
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
