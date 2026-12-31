package com.bivav.micdrop.app

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.view.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.Dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.bivav.micdrop.mochi.MochiView
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.tanh

/**
 * How the phone is being turned, for depth on Home: what is near moves one way, what is far the other. Turned once and held,
 * everything goes back to its place. The same as the iPhone's Tilt.swift.
 */
class Turning {
    /** To the right and down, -1..1: where something near goes. */
    var x by mutableFloatStateOf(0f)
        private set
    var y by mutableFloatStateOf(0f)
        private set
    private var aimX = 0.0
    private var aimY = 0.0
    private var shownX = 0.0
    private var shownY = 0.0

    /** How fast it is turned, to the right and down, in radians a second, for [dt] seconds. */
    fun step(across: Double, down: Double, dt: Double) {
        fun next(aim: Double, rate: Double) = ((aim + rate * dt * GAIN) * exp(-dt / BACK)).coerceIn(-1.4, 1.4)
        aimX = next(aimX, across)
        aimY = next(aimY, down)
    }

    fun show(dt: Double) {
        val part = 1 - exp(-dt * SOFT)
        shownX += (aimX - shownX) * part
        shownY += (aimY - shownY) * part
        val newX = tanh(shownX).toFloat()
        val newY = tanh(shownY).toFloat()
        if (abs(newX - x) > 0.0015f) x = newX // still: nothing is drawn again
        if (abs(newY - y) > 0.0015f) y = newY
    }

    fun stop() {
        aimX = 0.0
        aimY = 0.0
        shownX = 0.0
        shownY = 0.0
        x = 0f
        y = 0f
    }

    private companion object {
        /** How much a turn counts, and in how many seconds it goes back. */
        const val GAIN = 2.6
        const val BACK = 2.4
        const val SOFT = 11.0
    }
}

val LocalTurning = compositionLocalOf<Turning?> { null }

/** Follows the phone while the page can be seen. Nothing of it is kept. */
@Composable
fun rememberTurning(clock: PageClock): Turning {
    val turning = remember { Turning() }
    val view = LocalView.current
    LifecycleResumeEffect(turning, clock) {
        val sensors = view.context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val gyroscope = sensors.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
        val follows = object : SensorEventListener {
            private var last = 0L

            override fun onSensorChanged(event: SensorEvent) {
                val dt = if (last == 0L) 0.0 else min(0.05, (event.timestamp - last) / 1e9)
                last = event.timestamp
                val (aroundX, aroundY) = event.values.map(Float::toDouble)
                when (view.display?.rotation) { // the sensor stays with the phone, the page turns
                    Surface.ROTATION_90 -> turning.step(-aroundX, aroundY, dt)
                    Surface.ROTATION_180 -> turning.step(-aroundY, -aroundX, dt)
                    Surface.ROTATION_270 -> turning.step(aroundX, -aroundY, dt)
                    else -> turning.step(aroundY, aroundX, dt)
                }
            }

            override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) = Unit
        }
        clock.onMove = turning::show // the sensor says more often how it is turned
        if (gyroscope != null && !MochiView.isStill) sensors.registerListener(follows, gyroscope, SensorManager.SENSOR_DELAY_GAME)
        onPauseOrDispose {
            sensors.unregisterListener(follows)
            turning.stop()
        }
    }
    return turning
}

/** How far it moves when the phone is turned: in front of the screen above 0, behind it below 0. */
fun Modifier.depth(far: Dp): Modifier = composed {
    val turning = LocalTurning.current
    graphicsLayer {
        translationX = (turning?.x ?: 0f) * far.toPx()
        translationY = (turning?.y ?: 0f) * far.toPx() * 0.8f
    }
}
