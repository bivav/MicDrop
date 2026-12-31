package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.view.View
import android.view.ViewPropertyAnimator
import android.view.animation.Interpolator
import androidx.core.animation.doOnEnd
import androidx.core.graphics.withClip
import com.bivav.micdrop.core.generated.Design
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.sin
import kotlin.math.sqrt

/** How things move on the iPhone, so that the same numbers mean the same here. [bounce] is less than 1. */
class Spring(seconds: Double, bounce: Double) : Interpolator {
    private val damping = 1 - bounce
    private val waves = 2 * PI * LONG * sqrt(1 - damping * damping)
    private val slowing = 2 * PI * LONG * damping

    /** Until it rests. */
    val milliseconds = (seconds * LONG * 1000).toLong()

    override fun getInterpolation(input: Float): Float {
        if (input >= 1) return 1f
        val swing = if (waves == 0.0) 1 + slowing * input else cos(waves * input) + slowing / waves * sin(waves * input)
        return (1 - exp(-slowing * input) * swing).toFloat()
    }

    private companion object {
        const val LONG = 1.5
    }
}

fun ViewPropertyAnimator.with(spring: Spring): ViewPropertyAnimator = setStartDelay(0).setDuration(spring.milliseconds).setInterpolator(spring)

/** What something looked like, and where it was in the keyboard. */
class Seen(val picture: Bitmap, val place: Rect)

/**
 * A card that becomes the field its text is edited in, or the field that becomes its card again: one movement, over everything else.
 * Nothing is drawn until it [goes].
 */
@SuppressLint("ViewConstructor")
class Flight(private val look: Look, private val from: Seen) : View(look.context) {
    private var to: Seen? = null
    private var done = 0f
    private var start = Rect()
    private var animator: android.animation.ValueAnimator? = null
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = look.color(Design.Color.key) }
    private val ink = Paint(Paint.FILTER_BITMAP_FLAG)
    private val shape = RectF()

    /** [rise]: how much taller the keyboard has become, so that it sets out from where it was on the screen. */
    fun goes(to: Seen, rise: Int, end: () -> Unit) {
        this.to = to
        start = Rect(from.place).apply { offset(0, rise) }
        val spring = Spring(0.46, 0.16)
        animator = android.animation.ValueAnimator.ofFloat(0f, 1f).apply {
            duration = spring.milliseconds
            interpolator = spring
            addUpdateListener {
                done = it.animatedValue as Float
                invalidate()
            }
            doOnEnd { end() }
            start()
        }
    }

    override fun onDraw(canvas: Canvas) {
        val to = to ?: return
        fun between(a: Int, b: Int) = a + (b - a) * done
        shape.set(between(start.left, to.place.left), between(start.top, to.place.top), between(start.right, to.place.right), between(start.bottom, to.place.bottom))
        val corner = look.px(Design.Size.clipCorner)
        canvas.drawRoundRect(shape, corner, corner, fill)
        canvas.withClip(shape) {
            for ((picture, opacity) in listOf(from.picture to 1 - 2 * done, to.picture to 2 * done - 1)) {
                ink.alpha = (255 * opacity.coerceIn(0f, 1f)).toInt()
                if (ink.alpha > 0) drawBitmap(picture, shape.left, shape.centerY() - picture.height / 2f, ink)
            }
        }
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        animator?.cancel()
    }
}
