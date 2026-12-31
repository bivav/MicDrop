package com.bivav.micdrop

import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.FrameMetrics
import android.view.Window
import androidx.test.platform.app.InstrumentationRegistry
import java.util.concurrent.atomic.AtomicInteger

/** How many pictures a second are drawn of the whole window. */
fun Activity.drawnEachSecond(): Float {
    val count = AtomicInteger()
    val listener = Window.OnFrameMetricsAvailableListener { _: Window, _: FrameMetrics, missed: Int -> count.addAndGet(1 + missed) }
    val main = InstrumentationRegistry.getInstrumentation()::runOnMainSync
    main { window.addOnFrameMetricsAvailableListener(listener, Handler(Looper.getMainLooper())) }
    val began = SystemClock.uptimeMillis()
    SystemClock.sleep(3000)
    main { window.removeOnFrameMetricsAvailableListener(listener) }
    return count.get() * 1000f / (SystemClock.uptimeMillis() - began)
}
