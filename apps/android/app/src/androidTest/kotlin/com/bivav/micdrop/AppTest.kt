package com.bivav.micdrop

import androidx.activity.compose.setContent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsNotFocused
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeLeft
import androidx.test.core.app.ActivityScenario
import com.bivav.micdrop.app.AppModel
import com.bivav.micdrop.app.AppScreens
import com.bivav.micdrop.app.HomeScreen
import com.bivav.micdrop.app.MainActivity
import com.bivav.micdrop.app.MicDropTheme
import com.bivav.micdrop.app.PhoneSettings
import com.bivav.micdrop.core.ApiKeyFormat
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.LearnedWordsStore
import com.bivav.micdrop.core.WritingLanguage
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
        contacts.reset()
        app.vault.delete()
        app.directory.listFiles()?.forEach { it.deleteRecursively() }
        screen.runOnUiThread { app.getSystemService(android.content.ClipboardManager::class.java).clearPrimaryClip() }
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

    /** From the keyboard's menu, wherever the app was left. */
    @Test fun opensOnSettingsWhenTheKeyboardAsks() {
        open()
        screen.onNodeWithText(Strings.History.title).performClick()
        app.startActivity(MainActivity.settings(app))
        waitFor(Strings.Settings.longest)
        scrollTo(Strings.Dictionary.title)
        screen.onNodeWithText(Strings.Dictionary.title).performClick()
        waitWhile { screen.onAllNodesWithText(Strings.Settings.longest).fetchSemanticsNodes().isNotEmpty() }
        app.startActivity(MainActivity.settings(app))
        waitFor(Strings.Settings.longest)
        // Asked once: the next page that is opened stays, also when the phone is turned
        screen.onNodeWithText(Strings.History.title).performClick()
        waitWhile { screen.onAllNodesWithText(Strings.Settings.longest).fetchSemanticsNodes().isNotEmpty() }
        activity!!.recreate()
        screen.waitForIdle()
        assertTrue(screen.onAllNodesWithText(Strings.Settings.longest).fetchSemanticsNodes().isEmpty(), "it opens Settings again")
    }

    /** It wasn't open before. */
    @Test fun startsOnSettingsWhenTheKeyboardAsks() {
        activity = ActivityScenario.launch(MainActivity.settings(app))
        waitFor(Strings.Settings.longest)
        screen.onNodeWithText(Strings.History.title).performClick()
        waitWhile { screen.onAllNodesWithText(Strings.Settings.longest).fetchSemanticsNodes().isNotEmpty() }
        activity!!.recreate()
        screen.waitForIdle()
        assertTrue(screen.onAllNodesWithText(Strings.Settings.longest).fetchSemanticsNodes().isEmpty(), "it opens Settings again")
    }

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
        waitWhile { app.settings.load().maxRecordingSeconds != 30 }
        scrollTo(Strings.Settings.swipeSwitch)
        screen.onNodeWithText(Strings.Settings.swipeSwitch).performClick()
        waitWhile { app.settings.load().swipeTyping }
        scrollTo(Strings.Settings.liveRawSwitch)
        screen.onNodeWithText(Strings.Settings.liveRawSwitch).performClick()
        waitWhile { !app.settings.load().typesRawLive }
        scrollTo(Strings.History.keep)
        screen.onNodeWithText(Strings.History.keep).performClick()
        waitWhile { app.settings.load().keepsHistory }
        scrollTo(Strings.Settings.advanced)
        assertTrue(screen.onAllNodesWithText(Strings.Settings.withoutKeysSwitch).fetchSemanticsNodes().isEmpty(), "it is closed at first")
        screen.onNodeWithText(Strings.Settings.advanced).performClick()
        fun hint(last: String) = Strings.Settings.withoutKeysHint + "\n\n" + last
        scrollTo(hint(Strings.Settings.listeningHint))
        screen.onNodeWithText(Strings.Settings.withoutKeysSwitch).performClick()
        waitWhile { !app.settings.load().withoutKeys }
        assertFalse(app.settings.load().run { listensByItself || whistlePressesReturn })
        screen.onNodeWithText(Strings.Settings.whistleSwitch).performClick()
        waitWhile { !app.settings.load().whistlePressesReturn }
        screen.onNodeWithText(Strings.Settings.byItselfSwitch).performClick()
        waitWhile { !app.settings.load().listensByItself }
        // Dropped on the keyboard meanwhile
        app.settings.isMicDropped = true
        screen.runOnUiThread { app.model.readSettings() }
        scrollTo(hint(Strings.Settings.droppedHint))
        screen.onNodeWithText(Strings.Settings.byItselfSwitch).performClick()
        waitWhile { app.settings.load().listensByItself || app.settings.isMicDropped }
        scrollTo(hint(Strings.Settings.listeningHint))
        screen.onNode(hasScrollToNodeAction()).performScrollToNode(hasContentDescription(Strings.Settings.ownWords))
        screen.onNodeWithContentDescription(Strings.Settings.ownWords).performTextInput("Write like a pirate")
        waitWhile { app.settings.load().customPrompt != "Write like a pirate" }
        screen.onNodeWithContentDescription(Strings.Settings.ownWords).performTextClearance()
        waitWhile { app.settings.load().hasCustomPrompt }
    }

    /** So that a fault can be traced to the code it was built from. */
    @Test fun saysWhichBuildItIs() {
        val commit = app.assets.open("commit.txt").bufferedReader().use { it.readText().trim() }
        assertTrue(Regex("[0-9a-f]{7}\\+?").matches(commit), "“$commit” is no commit")
        open()
        screen.onNodeWithText(Strings.Settings.title).performClick()
        scrollTo(Strings.Settings.bottomBuilt(app.packageManager.getPackageInfo(app.packageName, 0).versionName!!, commit))
    }

    /** Nobody is asked by Android before MicDrop said why. */
    @Test fun saysWhyBeforeAndroidAsksForContacts() {
        contacts.wasOffered = false
        val model = AppModel(app)
        screen.runOnUiThread { model.refreshContacts() }
        var asked = 0
        open()
        activity!!.onActivity { it.setContent { MicDropTheme { AppScreens(model, PhoneSettings({}, {}, {}, { asked++ }), setup = done) } } }
        waitFor(Strings.Settings.contactsQuestionText)
        assertEquals(0, asked)
        assertTrue(contacts.wasOffered)
        screen.onNodeWithText(Strings.Settings.contactsNo).performClick()
        waitWhile { screen.onAllNodesWithText(Strings.Settings.contactsQuestionText).fetchSemanticsNodes().isNotEmpty() }
        assertEquals(0, asked)
        assertFalse(model.contacts.canBeOffered) // once is enough
        screen.onNodeWithText(Strings.Settings.title).performClick()
        scrollTo(Strings.Settings.keepingHint)
        scrollTo(Strings.Settings.contactsSwitch)
        screen.onNodeWithText(Strings.Settings.contactsSwitch).performClick()
        waitWhile { asked == 0 }
        assertFalse(model.contacts.isOn) // Android hasn't said yes
        contacts.isAllowed = true
        screen.runOnUiThread { model.refreshContacts() }
        waitWhile { !model.contacts.isOn }
        screen.onNodeWithText(Strings.Settings.contactsSwitch).performClick()
        waitWhile { model.contacts.isOn }
        assertEquals(1, asked)
        assertTrue(contacts.shortcuts().isEmpty())
    }

    /** Letters typed fast, or a slider that follows the finger. */
    @Test fun savesTheLastOfManyChanges() {
        val model = AppModel(app)
        screen.runOnUiThread { for (i in 1..200) model.change { it.copy(customPrompt = "$i") } }
        waitWhile { app.settings.load().customPrompt != "200" }
        Thread.sleep(500) // nothing older comes after it
        assertEquals("200", app.settings.load().customPrompt)
    }

    private fun openMenu(item: String) {
        screen.onNodeWithContentDescription(Strings.History.more).performClick()
        waitForButton(item)
        screen.onNode(hasText(item) and hasClickAction()).performClick()
    }

    @Test fun turnsTheClipboardOnAndClearsIt() {
        open()
        copy("copied before")
        screen.onNodeWithText(Strings.Clipboard.title).performClick()
        waitFor(Strings.Clipboard.off)
        assertTrue(keptCopies.clips.isEmpty())
        screen.onNodeWithText(Strings.Clipboard.turnOn).performClick()
        waitFor("copied before")
        assertEquals(listOf("copied before"), keptCopies.recent.map { it.text })
        assertTrue(app.settings.load().keepsClipboard)
        swipeOpen("copied before", Strings.Clipboard.favourite)
        waitWhile { keptCopies.favourites.isEmpty() }
        app.clipStore.change(1) { it.adding("another", System.currentTimeMillis()) }
        activity!!.recreate()
        waitFor("another")
        screen.onNodeWithText(Strings.Clipboard.keepingHint).assertDoesNotExist()
        screen.onNodeWithContentDescription(Strings.History.more).performClick()
        waitFor(Strings.Clipboard.keepingHint)
        screen.onNode(hasText(Strings.Settings.clearClipboard) and hasClickAction()).performClick()
        waitFor(Strings.Clipboard.clearQuestion)
        screen.onNodeWithText(Strings.Settings.clear).performClick()
        waitWhile { keptCopies.clips.map { it.text } != listOf("copied before") }
        // Off again: what is there stays, and the page says that nothing new comes.
        openMenu(Strings.Settings.clipboardSwitch)
        waitFor(Strings.Clipboard.offNote)
        waitWhile { app.settings.load().keepsClipboard }
        assertEquals(listOf("copied before"), keptCopies.clips.map { it.text })
    }

    private fun swipeOpen(text: String, act: String) {
        screen.onNodeWithText(text).performTouchInput { swipeLeft() }
        waitForNamed(act)
        screen.onNodeWithContentDescription(act).performClick()
    }

    /** A tap copies one, and what MicDrop copies itself isn't kept again. */
    @Test fun changesWhatWasCopied() {
        app.settings.update { it.copy(keepsClipboard = true) }
        val now = System.currentTimeMillis()
        app.clipStore.change(now) { it.adding("the older", now - 2).adding("the newer", now - 1) }
        open()
        screen.onNodeWithText(Strings.Clipboard.title).performClick()
        waitFor("the older")
        screen.onNodeWithText("the older").performClick()
        waitFor(Strings.History.copied)
        var copied = ""
        screen.runOnUiThread {
            assertEquals(null, app.clipboard.text())
            copied = app.getSystemService(android.content.ClipboardManager::class.java).primaryClip!!.getItemAt(0).text.toString()
        }
        assertEquals("the older", copied)
        // It moves up, but not under the finger
        waitWhile { keptCopies.recent.map { it.text } != listOf("the older", "the newer") }
        fun top(text: String) = screen.onNodeWithText(text).fetchSemanticsNode().boundsInRoot.top
        assertTrue(top("the newer") < top("the older"))
        screen.onNodeWithText(Strings.History.title).performClick()
        waitFor(Strings.History.empty)
        screen.onNodeWithText(Strings.Clipboard.title).performClick()
        waitFor("the older")
        waitWhile { top("the newer") < top("the older") }
        swipeOpen("the older", Strings.Clipboard.favourite)
        waitWhile { keptCopies.favourites.map { it.text } != listOf("the older") }
        swipeOpen("the older", Strings.Clipboard.unfavourite)
        waitWhile { keptCopies.favourites.isNotEmpty() }
        swipeOpen("the newer", Strings.Clipboard.delete)
        waitWhile { keptCopies.clips.map { it.text } != listOf("the older") }
    }

    private fun hold(text: String, act: String) {
        screen.onNodeWithText(text).performTouchInput { longClick() }
        waitForButton(act)
        screen.onNode(hasText(act) and hasClickAction()).performClick()
    }

    private fun write(field: String, text: String) {
        waitForNamed(field)
        screen.onNodeWithContentDescription(field).run {
            performTextClearance()
            performTextInput(text)
        }
    }

    private val named get() = keptCopies.favourites.map { it.name to it.text }

    /** It is a favourite then, and an empty name takes it away again. */
    @Test fun givesATextAName() {
        app.settings.update { it.copy(keepsClipboard = true) }
        app.clipStore.change(1) { it.adding("12 Lake Road", System.currentTimeMillis()) }
        open()
        screen.onNodeWithText(Strings.Clipboard.title).performClick()
        waitFor("12 Lake Road")
        hold("12 Lake Road", Strings.Clipboard.name)
        waitFor(Strings.Clipboard.nameTitle)
        write(Strings.Clipboard.nameField, "Home")
        screen.onNodeWithText(Strings.Clipboard.cancel).performClick()
        assertEquals(emptyList(), named)
        hold("12 Lake Road", Strings.Clipboard.name)
        write(Strings.Clipboard.nameField, "Home address")
        screen.onNodeWithText(Strings.Clipboard.save).performClick()
        waitWhile { named != listOf("Home address" to "12 Lake Road") }
        waitFor("Home address")
        hold("Home address", Strings.Clipboard.name)
        waitForNamed(Strings.Clipboard.nameField)
        screen.onNode(hasText("Home address") and hasSetTextAction()).assertExists() // the one it has, to change
        write(Strings.Clipboard.nameField, " ")
        screen.onNodeWithText(Strings.Clipboard.save).performClick()
        waitWhile { named != listOf(null to "12 Lake Road") }
        // Holding one copies it, too.
        hold("12 Lake Road", Strings.History.copy)
        waitFor(Strings.History.copied)
    }

    /** Also while copies aren't kept, and nothing is there yet. */
    @Test fun writesATextToKeep() {
        open()
        screen.onNodeWithText(Strings.Clipboard.title).performClick()
        waitForNamed(Strings.Clipboard.add)
        screen.onNodeWithContentDescription(Strings.Clipboard.add).performClick()
        waitFor(Strings.Clipboard.addHint)
        write(Strings.Clipboard.textField, "  ")
        screen.onNodeWithText(Strings.Clipboard.save).assertIsNotEnabled()
        write(Strings.Clipboard.textField, "Best,\nBibek")
        write(Strings.Clipboard.nameOptional, "Sign-off")
        screen.onNodeWithText(Strings.Clipboard.save).performClick()
        waitWhile { named != listOf("Sign-off" to "Best,\nBibek") }
        waitFor("Sign-off")
        assertFalse(app.settings.load().keepsClipboard)
        screen.onNodeWithContentDescription(Strings.Clipboard.add).performClick()
        write(Strings.Clipboard.textField, "On my way")
        screen.onNodeWithText(Strings.Clipboard.save).performClick()
        waitWhile { named != listOf(null to "On my way", "Sign-off" to "Best,\nBibek") }
    }

    @Test fun choosesTheLanguageItAlwaysWritesIn() {
        app.settings.update { it.copy(typesRawLive = true) }
        open()
        screen.onNodeWithText(Strings.Settings.title).performClick()
        waitFor(Strings.Settings.spokenLanguage)
        screen.onNodeWithText(Strings.Settings.writesIn).performClick()
        waitForButton(WritingLanguage.ROMANIZED_NEPALI.title)
        screen.onNodeWithText(WritingLanguage.ROMANIZED_NEPALI.title).performClick()
        waitWhile { app.settings.load().writesIn != WritingLanguage.ROMANIZED_NEPALI }
        scrollTo(Strings.Settings.liveRawSwitch)
        screen.onNodeWithText(Strings.Settings.liveRawSwitch).assertIsNotEnabled()
        // Raw is in it too, and the first page says so.
        show({ done }, style = WritingStyle.RAW, writesIn = WritingLanguage.ROMANIZED_NEPALI)
        waitFor(Strings.Settings.rawSummaryIn(WritingLanguage.ROMANIZED_NEPALI.title))
    }

    private fun scrollToNamed(name: String) = screen.onNode(hasScrollToNodeAction()).performScrollToNode(hasContentDescription(name))

    private fun openDictionary() {
        open()
        screen.onNodeWithText(Strings.Settings.title).performClick()
        scrollTo(Strings.Dictionary.title)
        screen.onNodeWithText(Strings.Dictionary.title).performClick()
        waitForNamed(Strings.Dictionary.field)
    }

    private fun names() = app.settings.load().names

    @Test fun keepsNames() {
        openDictionary()
        val field = screen.onNodeWithContentDescription(Strings.Dictionary.field)
        field.performTextInput("Bibek")
        field.performImeAction()
        waitWhile { names() != listOf("Bibek") }
        field.assertIsFocused() // for the next one
        field.performTextInput("Aarati\nKathmandu, bibek")
        field.performImeAction()
        waitWhile { names() != listOf("Aarati", "Kathmandu", "bibek") }
        scrollTo("Kathmandu")
        swipeOpen("Kathmandu", Strings.Dictionary.delete)
        waitWhile { names() != listOf("Aarati", "bibek") }
        // A tap changes one where it is.
        scrollTo("bibek")
        screen.onNodeWithText("bibek").performClick()
        waitForNamed(Strings.Dictionary.editField)
        screen.onNodeWithContentDescription(Strings.Dictionary.editField).performTextReplacement("Bibek Ji")
        screen.onNodeWithText(Strings.KeyEntry.save).performClick()
        waitWhile { names() != listOf("Aarati", "Bibek Ji") }
        // Whoever goes to another page without Done keeps the word too.
        scrollToNamed(Strings.Dictionary.field)
        field.performTextInput("Sunita")
        screen.onNodeWithText(Strings.Home.title).performClick()
        waitWhile { names() != listOf("Sunita", "Aarati", "Bibek Ji") }
    }

    /** It stays a learned one, and doesn't go to the user's own. */
    @Test fun correctsALearnedWord() {
        val store = LearnedWordsStore(app.directory)
        repeat(3) { store.learn("timi gardaii", isComplete = true) }
        openDictionary()
        scrollTo("gardaii")
        screen.onNodeWithText("gardaii").performClick()
        waitFor(Strings.Dictionary.learnedEditHint)
        val field = screen.onNodeWithContentDescription(Strings.Dictionary.editField)
        for (typed in listOf("", "gardai cha", "g4rdai")) {
            field.performTextReplacement(typed)
            screen.onNodeWithText(Strings.KeyEntry.save).assertIsNotEnabled()
        }
        field.performTextReplacement("gardai ")
        screen.onNodeWithText(Strings.KeyEntry.save).performClick()
        waitFor("gardai")
        screen.onNodeWithText("gardaii").assertDoesNotExist()
        assertEquals(emptyList<String>(), names())
        // The old one isn't learned again. Holding one offers it too.
        assertEquals(2, store.learn("gardaii", isComplete = true).count)
        hold("gardai", Strings.Dictionary.edit)
        waitFor(Strings.Dictionary.learnedEditHint)
        field.performTextReplacement("Gardai")
        screen.onNodeWithText(Strings.KeyEntry.save).performClick()
        waitFor("Gardai")
    }

    /** What was deleted isn't learned again, and what is added goes to the user's own. Search looks through both. */
    @Test fun managesLearnedWords() {
        val store = LearnedWordsStore(app.directory)
        repeat(3) { store.learn("gardai pashupati meeting", isComplete = true) }
        repeat(2) { store.learn("kasto", isComplete = true) }
        app.settings.update { it.copy(names = listOf("Lumbini")) }
        openDictionary()
        scrollTo("kasto")
        screen.onNodeWithText("meeting").assertDoesNotExist() // English has it
        swipeOpen("kasto", Strings.Dictionary.delete)
        waitWhile { store.load().count != 3 }
        assertEquals(3, store.learn("kasto", isComplete = true).count)
        scrollTo("pashupati")
        swipeOpen("pashupati", Strings.Dictionary.add)
        waitWhile { names() != listOf("pashupati", "Lumbini") }
        scrollToNamed(Strings.Dictionary.search)
        screen.onNodeWithContentDescription(Strings.Dictionary.search).performTextInput("GAR")
        waitFor("gardai")
        screen.onNodeWithText("Lumbini").assertDoesNotExist()
        screen.onNodeWithContentDescription(Strings.Dictionary.search).performTextReplacement("zzz")
        waitFor(Strings.History.notFound("zzz"))
        // Back goes to Settings.
        screen.onNodeWithContentDescription(Strings.App.back).performClick()
        waitFor(Strings.Settings.writesIn)
    }

    /** After a question. */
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
        clear(Strings.Settings.clearHistory, Strings.History.clearQuestion)
        waitWhile { app.history.all().isNotEmpty() }
        assertEquals(3, LearnedWordsStore(app.directory).load().count)
        scrollTo(Strings.Dictionary.title)
        screen.onNodeWithText(Strings.Dictionary.title).performClick()
        waitForNamed(Strings.Dictionary.field)
        scrollTo(Strings.Dictionary.clear)
        screen.onNodeWithText(Strings.Dictionary.clear).performClick()
        waitFor(Strings.Dictionary.clearQuestion)
        screen.onNodeWithText(Strings.KeyEntry.cancel).performClick()
        assertEquals(3, LearnedWordsStore(app.directory).load().count)
        clear(Strings.Dictionary.clear, Strings.Dictionary.clearQuestion)
        waitWhile { LearnedWordsStore(app.directory).load().count != 0 }
    }

    private fun remember(text: String?, status: DictationRecord.Status): DictationRecord {
        val now = System.currentTimeMillis()
        val record = app.history.begin("audio/ogg", rawMode = false, now = now)
            .copy(seconds = 3.0, raw = text, cleaned = text, status = status, lastError = if (text == null) "No connection" else null)
        app.history.audioFile(record.id).writeBytes(ByteArray(4000))
        app.history.update(record)
        return record
    }

    /** The keyboard adds to it without the app losing the focus. */
    @Test fun showsWhatWasJustSaidWhenHistoryOpens() {
        open()
        waitFor(Strings.History.title)
        Thread.sleep(1000) // what is read at the start is read
        remember("Said on Home", DictationRecord.Status.DONE)
        screen.onNodeWithText(Strings.History.title).performClick()
        waitFor("Said on Home")
        remember("Said while it is open", DictationRecord.Status.DONE)
        waitFor("Said while it is open")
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

    private fun show(setup: () -> AppModel.Setup, phone: PhoneSettings = PhoneSettings({}, {}, {}), style: WritingStyle = WritingStyle.BALANCED,
        writesIn: WritingLanguage? = null, enterKey: () -> Unit = {}) {
        var shown by mutableStateOf(style)
        activity!!.onActivity { it.setContent { MicDropTheme { HomeScreen(setup(), shown, { chosen -> shown = chosen }, phone, writesIn, enterKey = enterKey) } } }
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
        next(Strings.Setup.microphone, Strings.Setup.microphoneText, Strings.Setup.microphone, "microphone")
        setup = AppModel.Setup(isTurnedOn = true, isMicrophoneBlocked = true)
        next(Strings.Setup.microphone, Strings.Setup.microphoneOffText, Strings.Setup.openSettings, "microphone")
        setup = AppModel.Setup(isTurnedOn = true, hasMicrophone = true)
        next(Strings.Setup.keyTitle, Strings.Setup.keyText, Strings.Setup.addKey, "key")
        setup = AppModel.Setup(isTurnedOn = true, hasMicrophone = true, key = "sk-…", keyProblem = Strings.KeyEntry.noCredit)
        next(Strings.Setup.keyTitle, Strings.KeyEntry.noCredit, Strings.Setup.addKey, "key")
        setup = AppModel.Setup(isTurnedOn = true, hasMicrophone = true, key = "sk-…")
        next(Strings.Setup.chooseKeyboard, Strings.Setup.chooseKeyboardHint, Strings.Setup.chooseKeyboard, "choose")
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
