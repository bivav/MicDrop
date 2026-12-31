package com.bivav.micdrop.mochi

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.SurfaceTexture
import android.os.SystemClock
import android.view.TextureView
import kotlin.math.min

/** Where Mochi is drawn. [pose] draws one moment of it; what is around it shows through. */
open class MochiView(context: Context) : TextureView(context), TextureView.SurfaceTextureListener {
    private var painter: MochiPainter? = null
    private val levels = FloatArray(MochiPainter.LEVELS)

    /** Smaller than the view on a sharp screen, and made bigger again: nobody sees it, and the chip has half of the work. */
    private var shrink = 1f
    private val density = context.resources.displayMetrics.density

    /** The first picture is there. The painter says so on its own thread. */
    @Volatile var isDrawn = false
        private set

    /** A new picture is there, and gets to the screen with whatever is drawn next. What moves beside Mochi moves now: at its own time it would make the phone draw everything twice. */
    var onPicture: (() -> Unit)? = null

    init {
        isOpaque = false
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        @Suppress("LeakingThis")
        surfaceTextureListener = this
    }

    /** It can be drawn now. */
    protected open fun isReady() = Unit

    /** [x], [y] and [size] (half of its width) in pixels of the view. [voice]: how loud it was so many seconds ago. False when it is left out. */
    fun pose(look: Look, x: Float, y: Float, size: Float, voice: (Double) -> Double): Boolean {
        val painter = painter ?: return false
        val now = levels.copyOf()
        for (i in now.indices) now[i] = voice(i.toDouble() / (now.size - 1) * WaveMotion.MEMORY).toFloat().coerceIn(0f, 1f)
        return painter.paint(look, x * shrink, y * shrink, size * shrink, (width * shrink).toInt(), (height * shrink).toInt(), now) {
            isDrawn = true
            onPicture?.let { post(it) }
        }
    }

    private fun fit(surface: SurfaceTexture, width: Int, height: Int) {
        shrink = min(1f, SHARP / density)
        surface.setDefaultBufferSize((width * shrink).toInt().coerceAtLeast(1), (height * shrink).toInt().coerceAtLeast(1))
    }

    override fun onSurfaceTextureAvailable(surface: SurfaceTexture, width: Int, height: Int) {
        fit(surface, width, height)
        painter = MochiPainter(surface)
        isReady()
    }

    override fun onSurfaceTextureSizeChanged(surface: SurfaceTexture, width: Int, height: Int) {
        fit(surface, width, height)
        isReady()
    }

    /** The painter lets go of it when its last picture is done. */
    override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean {
        painter?.close() ?: return true
        painter = null
        isDrawn = false
        return false
    }

    override fun onSurfaceTextureUpdated(surface: SurfaceTexture) = Unit

    companion object {
        /** Pixels for each dp. */
        private const val SHARP = 2f

        /** Seconds from one picture to the next while it only breathes and looks around: that needs fewer than falling. */
        const val CALM = 0.028

        /** The user has turned animations off. */
        val isStill: Boolean get() = !ValueAnimator.areAnimatorsEnabled()

        fun now(): Double = SystemClock.uptimeMillis() / 1000.0
    }
}
