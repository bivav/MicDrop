package com.bivav.micdrop

import android.graphics.Rect
import android.os.SystemClock
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.core.view.children
import androidx.core.view.isVisible
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.keyboard.Feedback
import com.bivav.micdrop.keyboard.KeyboardController
import com.bivav.micdrop.keyboard.KeyboardView
import com.bivav.micdrop.keyboard.Mic
import com.bivav.micdrop.keyboard.MicRecorder
import com.bivav.micdrop.keyboard.Own
import com.bivav.micdrop.keyboard.Status
import com.bivav.micdrop.keyboard.StyleRow
import com.bivav.micdrop.keyboard.TextBox
import com.bivav.micdrop.keyboard.WithoutKeys
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import kotlinx.coroutines.Dispatchers

/** Everything in the bar of a keyboard without keys has room, on phones of every width. In dp. */
class BareBarTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private lateinit var scenario: ActivityScenario<TryActivity>
    private lateinit var activity: TryActivity
    private lateinit var keyboard: KeyboardView
    private lateinit var controller: KeyboardController

    @BeforeTest fun open() {
        scenario = ActivityScenario.launch(TryActivity::class.java)
        scenario.onActivity { activity = it }
    }

    @AfterTest fun close() = scenario.close()

    private fun show(width: Int) {
        instrumentation.runOnMainSync {
            controller = KeyboardController(
                com.bivav.micdrop.keyboard.Phone(
                    app.directory, MicRecorder(app, Dispatchers.IO), Silent, app.client, app.words, { true }, { true }, SystemClock::uptimeMillis, app.clipboard,
                ),
                app.scope, Dispatchers.IO, Dispatchers.Default,
            )
            controller.state.withoutKeys.value = WithoutKeys(isOn = true)
            keyboard = KeyboardView(activity, controller, app.emoji::contains, {}, {}, {}, Silent)
            val wide = (width * activity.resources.displayMetrics.density).toInt()
            activity.setContentView(FrameLayout(activity).apply { addView(keyboard, FrameLayout.LayoutParams(wide, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.CENTER)) })
        }
        SystemClock.sleep(600)
    }

    private fun status(status: Status) {
        instrumentation.runOnMainSync { controller.state.status.value = status }
        SystemClock.sleep(900)
    }

    private fun View.named(name: String): View? = if (!isVisible) null else if (contentDescription?.toString() == name) this else
        (this as? ViewGroup)?.children?.firstNotNullOfOrNull { it.named(name) }

    private fun place(name: String): Rect? {
        var place: Rect? = null
        instrumentation.runOnMainSync {
            keyboard.named(name)?.let { view -> place = Rect(0, 0, view.width, view.height).also { keyboard.offsetDescendantRectToMyCoords(view, it) } }
        }
        return place
    }

    /** All of them are there, inside, and none lies on another. */
    private fun check(names: List<String>, width: Int) {
        val places = names.map { assertNotNull(place(it), "“$it” is missing at $width") }
        for ((i, place) in places.withIndex()) {
            assertTrue(place.left >= 0 && place.right <= keyboard.width && place.width() > 0, "“${names[i]}” at $place of ${keyboard.width}, $width")
            if (i > 0) assertTrue(place.left >= places[i - 1].right, "“${names[i]}” lies on “${names[i - 1]}” at $width")
        }
    }

    private val level = Strings.Level.spoken(WritingStyle.BALANCED.title)
    private val mine = listOf(Strings.Strip.more, Strings.Key.returnKey, Strings.Key.delete, Strings.Voice.dictate)
    private val widths = listOf(320, 360, 393, 400, 411, 480)

    @Test fun everythingHasRoomOnEveryPhone() {
        for (width in widths) {
            show(width)
            check(listOf(Strings.Key.allKeys) + (if (width < 390) emptyList() else listOf(level)) + Strings.Strip.rewrite + mine, width)
            assertEquals(width >= 390, place(level) != null, "the style at $width")
            val delete = place(Strings.Key.delete)
            // After a dictation the row is there, and Delete stays where it was. Written again, two words are wider.
            for (versions in listOf(1, 3)) {
                val written = WritingStyle.entries.drop(1).associateWith { List(versions) { "" } }
                status(Status(canRewrite = true, row = StyleRow("", "", way = WritingStyle.POLISH, versions = written, place = TextBox.Place(0, "", ""))))
                val polish = if (versions > 1) Strings.Strip.version(WritingStyle.POLISH.title, "$versions") else WritingStyle.POLISH.title
                if (width >= 360) check(listOf(Strings.Strip.closeStyles, WritingStyle.RAW.title, polish, Strings.Key.delete, Strings.Voice.dictate), width)
                assertEquals(delete, place(Strings.Key.delete))
                if (width < 393) assertEquals(null, place(Strings.Key.returnKey), "there is no room for it at $width")
            }
            status(Status())
            assertEquals(delete, place(Strings.Key.delete))
        }
    }

    @Test fun whileSomebodyTalksOnlyWhatIsNeededIsThere() {
        for (width in widths) {
            show(width)
            for (talks in listOf(Status(mic = Mic.Recording(3, isRaw = false)), Status(own = Own.TALKING))) {
                status(talks)
                check(listOf(Strings.Key.allKeys, Strings.Voice.cancel, Strings.Voice.finish), width)
                for (name in mine.dropLast(1)) assertEquals(null, place(name), "“$name” at $width")
            }
            status(Status(own = Own.QUIET)) // it only waits for somebody to talk
            check(listOf(Strings.Key.allKeys) + Strings.Strip.rewrite + mine.dropLast(1) + Strings.Voice.finish, width)
        }
    }

    private object Silent : Feedback {
        override fun key() = Unit
        override fun button() = Unit
        override fun thud(isFirst: Boolean) = Unit
    }
}
