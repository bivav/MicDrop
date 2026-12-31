package com.bivav.micdrop

import android.animation.ValueAnimator
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import androidx.activity.compose.setContent
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.bivav.micdrop.app.AppModel
import com.bivav.micdrop.app.HomeScreen
import com.bivav.micdrop.app.MicDropTheme
import com.bivav.micdrop.app.PhoneSettings
import com.bivav.micdrop.core.WritingStyle
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertTrue

/** The first page is always moving a little. An old phone got hot of it, and its keys came late. */
class HomeRestTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private lateinit var scenario: ActivityScenario<TryActivity>
    private lateinit var activity: TryActivity
    private var speed = ""

    private fun shell(command: String) =
        ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand(command)).bufferedReader().use { it.readText() }

    @BeforeTest fun open() {
        speed = shell("settings get global animator_duration_scale").trim()
        shell("settings put global animator_duration_scale 1")
        while (!ValueAnimator.areAnimatorsEnabled()) SystemClock.sleep(20)
        scenario = ActivityScenario.launch(TryActivity::class.java)
        scenario.onActivity { activity = it }
    }

    @AfterTest fun close() {
        instrumentation.runOnMainSync { activity.setContent {} }
        scenario.close()
        if (speed == "null") shell("settings delete global animator_duration_scale") else shell("settings put global animator_duration_scale $speed")
    }

    private fun drawn(setup: AppModel.Setup): Float {
        instrumentation.runOnMainSync {
            activity.setContent { MicDropTheme { HomeScreen(setup, WritingStyle.POLISH, {}, PhoneSettings({}, {}, {}), enterKey = {}) } }
        }
        SystemClock.sleep(3000) // everything comes to its place first
        return activity.drawnEachSecond()
    }

    @Test fun itDrawsHalfOfThePicturesWhileNothingHappens() {
        val drawn = drawn(AppModel.Setup(isTurnedOn = true, isChosen = true, hasMicrophone = true, key = "sk-…made"))
        assertTrue(drawn in 15f..40f, "$drawn pictures a second")
    }

    @Test fun itDrawsHalfOfThemDuringTheSetup() {
        val drawn = drawn(AppModel.Setup(isTurnedOn = true))
        assertTrue(drawn in 15f..40f, "$drawn pictures a second")
    }
}
