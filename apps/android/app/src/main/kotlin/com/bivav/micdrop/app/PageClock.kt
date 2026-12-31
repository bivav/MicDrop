package com.bivav.micdrop.app

import android.view.Choreographer
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.bivav.micdrop.mochi.MochiView
import kotlin.math.min

/**
 * What always moves a little on Home goes by this: the light, what floats, and the depth. It moves together with Mochi's pictures,
 * about 30 a second. Each at its own time, an old phone drew the whole page 60 times a second, got hot, and the keys came late.
 */
class PageClock {
    /** In seconds. */
    var time by mutableDoubleStateOf(0.0)
        private set

    /** It moves on, by so many seconds. */
    var onMove: (Double) -> Unit = {}

    /** Mochi has a new picture. When it falls it has more of them than the page needs. */
    fun mochiIsDrawn(now: Double) {
        if (now - time >= MochiView.CALM) move(now)
    }

    /** Something can be drawn. Only counts when nothing comes from Mochi: some phones can't draw it. */
    fun screenIsReady(now: Double) {
        if (now - time >= ALONE) move(now)
    }

    private fun move(now: Double) {
        val passed = min(0.05, now - time)
        // At once: written the usual way, Compose may see it one picture later, and draws once more for it
        Snapshot.withMutableSnapshot {
            time = now
            onMove(passed)
        }
    }

    private companion object {
        const val ALONE = 0.06
    }
}

val LocalPageClock = compositionLocalOf<PageClock?> { null }

/** A page that moves while it can be seen. */
@Composable
fun Moving(page: @Composable () -> Unit) {
    val clock = remember { PageClock() }
    LifecycleResumeEffect(clock) {
        val screen = object : Choreographer.FrameCallback {
            override fun doFrame(nanos: Long) {
                Choreographer.getInstance().postFrameCallback(this)
                clock.screenIsReady(MochiView.now())
            }
        }
        if (!MochiView.isStill) Choreographer.getInstance().postFrameCallback(screen)
        onPauseOrDispose { Choreographer.getInstance().removeFrameCallback(screen) }
    }
    CompositionLocalProvider(LocalPageClock provides clock, LocalTurning provides rememberTurning(clock), content = page)
}
