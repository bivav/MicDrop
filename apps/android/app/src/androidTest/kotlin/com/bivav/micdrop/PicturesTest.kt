package com.bivav.micdrop

import android.content.res.Configuration
import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.ContextThemeWrapper
import android.view.PixelCopy
import android.view.View
import android.widget.FrameLayout
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import androidx.core.view.ViewCompat
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.test.core.app.ActivityScenario
import com.bivav.micdrop.app.AppModel
import com.bivav.micdrop.app.AddForm
import com.bivav.micdrop.app.ClipActs
import com.bivav.micdrop.app.ClipboardScreen
import com.bivav.micdrop.app.DictionaryActs
import com.bivav.micdrop.app.DictionaryScreen
import com.bivav.micdrop.app.HistoryActs
import com.bivav.micdrop.app.HistoryScreen
import com.bivav.micdrop.app.HomeScreen
import com.bivav.micdrop.app.KeyForm
import com.bivav.micdrop.app.MicDropTheme
import com.bivav.micdrop.app.PhoneSettings
import com.bivav.micdrop.app.SettingsActs
import com.bivav.micdrop.app.SettingsScreen
import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.Clip
import com.bivav.micdrop.core.ClipList
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.ShiftState
import com.bivav.micdrop.core.WritingLanguage
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.keyboard.Copied
import com.bivav.micdrop.keyboard.Draft
import com.bivav.micdrop.keyboard.Feedback
import com.bivav.micdrop.keyboard.KeyboardController
import com.bivav.micdrop.keyboard.KeyboardState
import com.bivav.micdrop.keyboard.KeyboardView
import com.bivav.micdrop.keyboard.Menu
import com.bivav.micdrop.keyboard.Mic
import com.bivav.micdrop.keyboard.MicRecorder
import com.bivav.micdrop.keyboard.Own
import com.bivav.micdrop.keyboard.Screen
import com.bivav.micdrop.keyboard.Status
import com.bivav.micdrop.keyboard.StyleRow
import com.bivav.micdrop.keyboard.TextBox
import com.bivav.micdrop.keyboard.WithoutKeys
import java.io.File
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.Dispatchers
import org.json.JSONArray
import org.json.JSONObject

/**
 * Draws every scene in shared/pictures/scenes.json, as big as the iPhone's: 393 dp wide, two pixels each.
 * tools/pictures/android.sh fetches them.
 */
class PicturesTest {
    private val scenes = JSONObject(testAssets("scenes.json"))
    private val content = scenes.getJSONObject("content")
    private val output = File(app.filesDir, "pictures").apply { mkdirs() }
    private lateinit var activity: ActivityScenario<TryActivity>

    @BeforeTest fun open() {
        app.directory.listFiles()?.forEach { it.deleteRecursively() }
        Locale.setDefault(Locale.US)
        TimeZone.setDefault(TimeZone.getTimeZone("UTC"))
        activity = ActivityScenario.launch(TryActivity::class.java)
    }

    @AfterTest fun close() = activity.close()

    @Test fun keyboard() {
        for (name in scenes.getJSONArray("keyboard").strings() + scenes.getJSONArray("android").strings()) {
            val rows = Design.Size.keyRows + if (name == "clipboard-edit" || name.startsWith("emoji-search")) 1 else 0
            val isBare = name.startsWith("bare-") && !name.endsWith("-opened") && name != "bare-clipboard"
            val height = if (isBare) 0 else (Design.Size.strip + rows * Design.Size.keyRow).toInt() // without keys it is as tall as it wants to be
            val hold = { view: View -> if (name == "clipboard-hold") (view as KeyboardView).holdClip(favourites.size) } // the first recent one
            draw(name, height, hold) { context ->
                val controller = KeyboardController(
                    com.bivav.micdrop.keyboard.Phone(app.directory, MicRecorder(app, Dispatchers.IO), Silent, app.client, app.words, { true }, { true }, SystemClock::uptimeMillis, app.clipboard),
                    app.scope, Dispatchers.IO, Dispatchers.Default,
                )
                stage(name, controller.state)
                KeyboardView(context, controller, app.emoji::contains, {}, {}, {}, Silent)
            }
        }
    }

    private val favourites = content.getJSONArray("clipboardFavourites").strings()
    private val copied = ClipList(
        favourites.mapIndexed { i, text -> Clip("favourite $i", text, copiedAt = 0, favouriteSince = 100L - i) } +
            content.getJSONArray("clipboardRecent").strings().mapIndexed { i, text -> Clip("recent $i", text, copiedAt = 100L - i) },
    )

    /** The app says when, too: an hour apart, as on the iPhone. */
    private val dated = ClipList(copied.clips.asReversed().mapIndexed { i, clip -> clip.copy(copiedAt = 1_797_940_800_000 + i * 3_600_000) }.asReversed())

    private fun stage(scene: String, state: KeyboardState) {
        state.withoutKeys.value = WithoutKeys(isOn = scene.startsWith("bare-"), hasKeysOpen = scene.endsWith("-opened"))
        val name = scene.removePrefix("bare-").removeSuffix("-opened")
        fun row(way: WritingStyle, versions: Int = 1) =
            Status(canRewrite = true, row = StyleRow("", "", way = way, versions = mapOf(way to List(versions) { "" }), place = TextBox.Place(0, "", "")))
        fun status(status: Status) = run { state.status.value = status }
        fun search(query: String) {
            state.emojiQuery.value = content.getString(query)
            state.screen.value = Screen.EMOJI_SEARCH
        }
        when (name) {
            "keys-light", "keys-dark" -> Unit
            "keys-shift" -> state.keys.value = state.keys.value.copy(shift = ShiftState.ONCE)
            "symbols" -> state.keys.value = state.keys.value.copy(page = 1)
            "symbols-more" -> state.keys.value = state.keys.value.copy(page = 2)
            "suggestions" -> {
                status(Status(isTyping = true))
                state.suggestions.value = content.getJSONArray("suggestions").strings()
            }
            "fix-offered" -> status(Status(canRewrite = true, menu = Menu(canUndo = false, canRedo = false)))
            "fix-undo" -> status(Status(canRewrite = true, menu = Menu(canUndo = true, canRedo = false)))
            "languages" -> status(Status(canRewrite = true, writesIn = WritingLanguage.NEPALI, menu = Menu(canUndo = false, canRedo = false, showsLanguages = true)))
            "restyle" -> status(row(WritingStyle.POLISH, versions = 2))
            "error" -> status(Status(mic = Mic.Message(content.getString("error"))))
            "voice-starting" -> status(Status(isStarting = true))
            "voice-listening", "voice-listening-dark" -> {
                state.levels.value = List(KeyboardState.LEVELS) { 0.75f }
                status(Status(mic = Mic.Recording(content.getInt("voiceSeconds"), isRaw = false)))
            }
            "voice-writing" -> status(Status(mic = Mic.Processing))
            "listening-waits" -> status(Status(own = Own.QUIET))
            "listening-writes" -> status(Status(own = Own.QUIET, sentences = 1))
            "whistle-waits" -> status(Status(hearsWhistles = true))
            "voice-done" -> status(row(WritingStyle.BALANCED))
            "emoji-panel" -> state.screen.value = Screen.EMOJI
            "emoji-search" -> search("emojiSearch")
            "emoji-search-empty" -> search("emojiSearchEmpty")
            "clipboard", "clipboard-dark", "clipboard-hold" -> state.copied.value = Copied(isOn = true, copied)
            "clipboard-edit" -> {
                state.draft.value = Draft("", content.getString("clipboardEdit"))
                state.screen.value = Screen.CLIPBOARD_EDIT
            }
            "clipboard-off" -> state.copied.value = Copied(isOn = false, ClipList())
            "clipboard-empty" -> state.copied.value = Copied(isOn = true, ClipList())
            else -> error("no such scene: $name")
        }
        if (name.startsWith("clipboard") && name != "clipboard-edit") state.screen.value = Screen.CLIPBOARD
    }

    @Test fun app() {
        val phone = PhoneSettings({}, {}, {})
        val history = HistoryActs(emptySet(), {}, {}, {})
        val settings = SettingsActs({}, {}, {}, {})
        val dictionary = DictionaryActs({}, { _, _ -> }, {}, {}, {})
        val copies = ClipActs({}, {}, { _, _ -> }, { _, _ -> }, { _, _ -> }, {}, {})
        val none = AppModel.Setup(isTurnedOn = true, isChosen = true)
        val all = AppModel.Setup(isTurnedOn = true, isChosen = true, hasMicrophone = true, key = "sk-…")
        for (name in scenes.getJSONArray("app").strings()) {
            compose(name) {
                when (name) {
                    "setup", "setup-dark" -> HomeScreen(none, WritingStyle.BALANCED, {}, phone) {}
                    "home", "home-dark" -> HomeScreen(all, WritingStyle.BALANCED, {}, phone) {}
                    "history", "history-off" -> HistoryScreen(records(), isKept = name == "history", {}, history)
                    "history-open" -> HistoryScreen(records("um so running late, be there in like ten minutes"), isKept = true, {}, history, opened = "0")
                    "history-empty", "history-off-empty" -> HistoryScreen(emptyList(), isKept = name == "history-empty", {}, history)
                    "settings" -> SettingsScreen(AppSettings(), {}, all, Strings.Settings.bottom("1.0"), settings)
                    "dictionary", "dictionary-dark" ->
                        DictionaryScreen(content.getJSONArray("dictionaryYours").strings(), content.getJSONArray("dictionaryLearned").strings(), dictionary)
                    "dictionary-empty" -> DictionaryScreen(emptyList(), emptyList(), dictionary)
                    "settings-advanced" -> SettingsScreen(AppSettings(), {}, all, Strings.Settings.bottom("1.0"), settings, showsAdvanced = true)
                    "copies", "copies-off" -> ClipboardScreen(if (name == "copies") dated else ClipList(), isKept = name == "copies", canClear = true, copies)
                    "copies-named" -> ClipboardScreen(ClipList(dated.clips.map { if (it.text == favourites.first()) it.copy(name = "Home address") else it }), isKept = true, canClear = true, copies)
                    "copies-add" -> Box(contentAlignment = Alignment.Center) {
                        ClipboardScreen(ClipList(), isKept = true, canClear = true, copies)
                        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.32f)))
                        AddForm({ _, _ -> }, {}, opensKeyboard = false)
                    }
                    "key-entry" -> Box(contentAlignment = Alignment.Center) {
                        SettingsScreen(AppSettings(), {}, none, Strings.Settings.bottom("1.0"), settings)
                        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.32f)))
                        KeyForm({}, {})
                    }
                    else -> error("no such scene: $name")
                }
            }
        }
    }

    /** Fixed dates, so the rows always read the same. [heard] is what was said in the newest. */
    private fun records(heard: String? = null): List<DictationRecord> {
        val entries = content.getJSONArray("history")
        return List(entries.length()) { i ->
            val entry = entries.getJSONObject(i)
            val text = entry.getString("text")
            val hours = entries.length() - 1 - i
            DictationRecord("$i", 1_797_940_800_000 + hours * 3_600_000, entry.getDouble("seconds"), if (i == 0) heard ?: text else text, text, DictationRecord.Status.DONE, mimeType = "audio/ogg")
        }
    }

    // Drawing

    /** One is taller, down to where it opens. */
    private fun compose(name: String, screen: @Composable () -> Unit) = draw(name, if (name == "settings-advanced") 1100 else 852) { context ->
        ComposeView(context).apply {
            setContent {
                CompositionLocalProvider(LocalConfiguration provides context.resources.configuration, LocalDensity provides Density(SCALE.toFloat())) {
                    MicDropTheme(screen)
                }
            }
        }
    }

    private fun draw(name: String, height: Int, act: (View) -> Unit = {}, make: (ContextThemeWrapper) -> View) {
        lateinit var frame: FrameLayout
        activity.onActivity {
            val isDark = name.endsWith("-dark")
            val configuration = Configuration(it.resources.configuration).apply {
                densityDpi = 160 * SCALE
                fontScale = 1f
                uiMode = uiMode and Configuration.UI_MODE_NIGHT_MASK.inv() or if (isDark) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
            }
            val context = ContextThemeWrapper(it, R.style.AppTheme).apply { applyOverrideConfiguration(configuration) }
            WindowCompat.setDecorFitsSystemWindows(it.window, false)
            frame = FrameLayout(it)
            ViewCompat.setOnApplyWindowInsetsListener(frame) { _, _ -> WindowInsetsCompat.CONSUMED }
            frame.addView(make(context), FrameLayout.LayoutParams(WIDTH * SCALE, if (height == 0) FrameLayout.LayoutParams.WRAP_CONTENT else height * SCALE).apply { topMargin = 160 })
            it.setContentView(frame)
        }
        SystemClock.sleep(300)
        activity.onActivity { act(frame.getChildAt(0)) }
        SystemClock.sleep(400)
        val picture = Bitmap.createBitmap(WIDTH * SCALE, frame.getChildAt(0).height, Bitmap.Config.ARGB_8888)
        val done = CountDownLatch(1)
        var result = -1
        activity.onActivity {
            val at = IntArray(2).also(frame.getChildAt(0)::getLocationInWindow)
            val area = android.graphics.Rect(at[0], at[1], at[0] + picture.width, at[1] + picture.height)
            PixelCopy.request(it.window, area, picture, { copied ->
                result = copied
                done.countDown()
            }, Handler(Looper.getMainLooper()))
        }
        assertTrue(done.await(5, TimeUnit.SECONDS))
        assertEquals(PixelCopy.SUCCESS, result)
        File(output, "$name.png").outputStream().use { picture.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    private object Silent : Feedback {
        override fun key() = Unit
        override fun button() = Unit
        override fun thud(isFirst: Boolean) = Unit
    }

    private fun JSONArray.strings() = List(length(), ::getString)

    private companion object {
        const val WIDTH = 393
        const val SCALE = 2
    }
}

private fun testAssets(name: String) =
    androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().context.assets.open(name).use { it.readBytes().decodeToString() }
