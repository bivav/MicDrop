package com.bivav.micdrop

import android.animation.ValueAnimator
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.Gravity
import android.view.MotionEvent
import android.view.PixelCopy
import android.widget.FrameLayout
import androidx.core.view.children
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.keyboard.Feedback
import com.bivav.micdrop.keyboard.KeyboardController
import com.bivav.micdrop.keyboard.KeyboardView
import com.bivav.micdrop.keyboard.Mic
import com.bivav.micdrop.keyboard.MicRecorder
import com.bivav.micdrop.keyboard.Own
import com.bivav.micdrop.keyboard.Status
import com.bivav.micdrop.keyboard.WithoutKeys
import com.bivav.micdrop.mochi.MochiView
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail
import kotlinx.coroutines.Dispatchers

/** Mochi in the mic button, as it is on the screen. */
class MochiSeatTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val automation = instrumentation.uiAutomation
    private lateinit var scenario: ActivityScenario<TryActivity>
    private lateinit var activity: TryActivity
    private lateinit var controller: KeyboardController
    private lateinit var keyboard: KeyboardView
    private var speed = ""

    @BeforeTest fun open() {
        speed = shell("settings get global animator_duration_scale").trim()
        animate(true)
        scenario = ActivityScenario.launch(TryActivity::class.java)
        scenario.onActivity { activity = it }
        onScreen {
            controller = KeyboardController(
                com.bivav.micdrop.keyboard.Phone(
                    app.directory, MicRecorder(app, Dispatchers.IO), Silent, app.client, app.words, { true }, { true }, SystemClock::uptimeMillis, app.clipboard,
                ),
                app.scope, Dispatchers.IO, Dispatchers.Default,
            )
            keyboard = KeyboardView(it, controller, app.emoji::contains, {}, {}, {}, Silent)
            val frame = FrameLayout(it)
            frame.addView(keyboard, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.CENTER))
            it.setContentView(frame)
        }
        SystemClock.sleep(500)
    }

    @AfterTest fun close() {
        // Closing waits until nothing moves any more
        show(Status())
        eventually({ "it stays" }) { !isThere }
        scenario.close()
        if (speed == "null") shell("settings delete global animator_duration_scale") else shell("settings put global animator_duration_scale $speed")
    }

    /** Without waiting until nothing moves any more: Mochi does. */
    private fun onScreen(act: (TryActivity) -> Unit) = instrumentation.runOnMainSync { act(activity) }

    private fun shell(command: String) =
        ParcelFileDescriptor.AutoCloseInputStream(automation.executeShellCommand(command)).bufferedReader().use { it.readText() }

    private fun animate(moves: Boolean) {
        shell("settings put global animator_duration_scale ${if (moves) 1 else 0}")
        eventually({ "animations stay as they were" }) { ValueAnimator.areAnimatorsEnabled() == moves }
    }

    private fun show(status: Status) = onScreen { controller.state.status.value = status }
    private fun starts() = show(Status(isStarting = true))
    private fun listens() = show(Status(mic = Mic.Recording(seconds = 0, isRaw = false)))

    /** How much of Mochi's colours is in the round end of the button and on the keys, and how much there is as dark as its eyes. In dp². */
    private class Seen(val seat: Float, val dark: Float, val keys: Float)

    private fun look(): Seen {
        val copied = CountDownLatch(1)
        lateinit var picture: Bitmap
        var density = 1f
        onScreen {
            density = it.resources.displayMetrics.density
            picture = Bitmap.createBitmap(keyboard.width, keyboard.height, Bitmap.Config.ARGB_8888)
            val at = IntArray(2).also(keyboard::getLocationInWindow)
            PixelCopy.request(it.window, Rect(at[0], at[1], at[0] + picture.width, at[1] + picture.height), picture, { copied.countDown() }, Handler(Looper.getMainLooper()))
        }
        assertTrue(copied.await(5, TimeUnit.SECONDS))
        val strip = (Design.Size.strip * density).toInt()
        val end = picture.width - ((Design.Size.stripPadding + Design.Size.stripMic) * density).toInt()
        var seat = 0
        var dark = 0
        var keys = 0
        val line = IntArray(picture.width)
        for (y in 0 until picture.height) {
            picture.getPixels(line, 0, line.size, 0, y, line.size, 1)
            for ((x, color) in line.withIndex()) {
                val isPink = Color.red(color) > 200 && Color.red(color) - Color.green(color) > 60
                if (y >= strip) {
                    if (isPink) keys++
                } else if (x >= end) {
                    if (isPink) seat++
                    if (Color.red(color) < 130 && Color.green(color) < 60) dark++
                }
            }
        }
        val dot = density * density
        return Seen(seat / dot, dark / dot, keys / dot)
    }

    private val isThere: Boolean
        get() {
            var has = false
            onScreen { has = keyboard.children.any { it is MochiView } }
            return has
        }

    private fun eventually(problem: () -> String, isTrue: () -> Boolean) {
        val end = SystemClock.uptimeMillis() + 8000
        while (!isTrue()) {
            if (SystemClock.uptimeMillis() > end) fail(problem())
            SystemClock.sleep(50)
        }
    }

    private fun waitUntilItSits() {
        eventually({ "it isn't in the button: ${look().seat} dp²" }) { look().seat > MOCHI }
        SystemClock.sleep(800) // it bounces first
    }

    @Test fun itSitsInTheMicWhileItListens() {
        assertTrue(look().seat < 1)
        starts()
        listens()
        waitUntilItSits()
        val seen = look()
        assertTrue(seen.seat > MOCHI, "only ${seen.seat} dp²")
        assertEquals(0f, seen.keys, "some of it is on the keys")
    }

    /** The keys share a thread with it: on an old phone they came late. */
    @Test fun itDrawsHalfOfThePicturesWhileItSits() {
        listens()
        waitUntilItSits()
        SystemClock.sleep(700)
        val drawn = activity.drawnEachSecond()
        assertTrue(drawn in 5f..40f, "$drawn pictures a second")
    }

    /** That of P is just where Mochi sits. */
    @Test fun theBubbleOfAKeyRisesOverIt() {
        listens()
        waitUntilItSits()
        fun touch(action: Int) = onScreen {
            val dp = it.resources.displayMetrics.density
            val now = SystemClock.uptimeMillis()
            MotionEvent.obtain(now, now, action, keyboard.width - 20 * dp, (Design.Size.strip + Design.Size.keyRow / 2) * dp, 0).run {
                keyboard.dispatchTouchEvent(this)
                recycle()
            }
        }
        val before = look().seat
        touch(MotionEvent.ACTION_DOWN)
        eventually({ "Mochi covers the bubble: ${look().seat} of $before dp²" }) { look().seat < before / 2 }
        touch(MotionEvent.ACTION_CANCEL)
    }

    /** The phone was turned: a new keyboard takes over while it listens. */
    @Test fun itSitsInAKeyboardThatOpensWhileItListens() {
        listens()
        onScreen {
            val frame = keyboard.parent as FrameLayout
            frame.removeView(keyboard)
            keyboard = KeyboardView(it, controller, app.emoji::contains, {}, {}, {}, Silent)
            frame.addView(keyboard, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.CENTER))
        }
        waitUntilItSits()
    }

    @Test fun itSleepsUntilTheMicrophoneListens() {
        starts()
        waitUntilItSits()
        val asleep = look().dark
        listens()
        eventually({ "its eyes stay closed" }) { look().dark > asleep + 3 }
    }

    @Test fun itDropsOntoTheKeysAndTheMicComesBack() {
        listens()
        waitUntilItSits()
        show(Status(mic = Mic.Processing))
        eventually({ "it isn't on the keys" }) { look().run { keys > MOCHI && seat < 1 } }
        eventually({ "it stays" }) { !isThere }
        assertEquals(0f, look().keys)
        show(Status())
        eventually({ "the mic isn't back" }) { look().dark > 10 }
    }

    /** There is nothing to land on. */
    @Test fun withoutKeysItFallsOutOfTheKeyboard() {
        onScreen { controller.state.withoutKeys.value = WithoutKeys(isOn = true) }
        SystemClock.sleep(300)
        listens()
        waitUntilItSits()
        show(Status(mic = Mic.Processing))
        eventually({ "it lies there" }) { look().run { seat < 1 && keys < 1 } && isThere }
        eventually({ "it stays" }) { !isThere }
        show(Status())
        eventually({ "the mic isn't back" }) { look().dark > 10 }
    }

    /** The bar moves with its button when the keys of a keyboard without keys come, and when they go. */
    @Test fun itGoesAlongWhenTheKeysComeAndGo() {
        onScreen { controller.state.withoutKeys.value = WithoutKeys(isOn = true) }
        SystemClock.sleep(300)
        listens()
        waitUntilItSits()
        val before = look().seat
        repeat(2) {
            onScreen { controller.tapKeys() }
            SystemClock.sleep(900)
            look().run { assertTrue(abs(seat - before) < MOCHI / 4 && keys < 1, "$seat of $before dp² in the button, $keys below") }
        }
    }

    @Test fun cancelTakesItAway() {
        listens()
        waitUntilItSits()
        show(Status())
        eventually({ "it stays" }) { look().keys.also { assertEquals(0f, it, "only what is done is dropped") }; !isThere }
        eventually({ "the mic isn't back" }) { look().run { seat < 1 && dark > 10 } }
    }

    /** It listened by itself, and somebody tapped the mic, or typed in the middle of a sentence. ✕ only makes it go away. */
    @Test fun itFallsWhenTheMicIsDropped() {
        for ((after, falls) in listOf(Status(isTappedOff = true) to true, Status(sentences = 1) to true, Status() to false)) {
            show(Status(own = Own.QUIET))
            waitUntilItSits()
            show(after)
            if (falls) eventually({ "it isn't on the keys" }) { look().run { keys > MOCHI && seat < 1 } }
            eventually({ "it stays" }) { look().keys.also { if (!falls) assertEquals(0f, it, "it falls") }; !isThere }
        }
    }

    @Test fun itKeepsStillWithAnimationsOff() {
        animate(false)
        listens()
        waitUntilItSits()
        val before = look().seat
        SystemClock.sleep(500)
        assertTrue(abs(look().seat - before) < 0.5f, "it moves")
        show(Status(mic = Mic.Processing))
        eventually({ "it stays" }) { !isThere }
        assertEquals(0f, look().keys)
    }

    private object Silent : Feedback {
        override fun key() = Unit
        override fun button() = Unit
        override fun thud(isFirst: Boolean) = Unit
    }

    private companion object {
        /** The mic alone is much less than this, also when it is pink. In dp². */
        const val MOCHI = 150f
    }
}
