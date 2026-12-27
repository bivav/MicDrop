package com.bivav.micdrop.keyboard

import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.drawable.Drawable
import android.view.View
import android.view.animation.DecelerateInterpolator
import android.view.animation.OvershootInterpolator
import androidx.core.view.isVisible
import com.bivav.micdrop.core.generated.Design

/**
 * What the buttons above the keys are made of. The iPhone has glass for it: here it is a fill with light along its edge and a
 * soft shadow below. [height]: of what is drawn, in the middle of a view that is taller, for the finger. 0 fills the view.
 */
class Glass(
    look: Look, color: Int = look.color(Design.Color.barGlass), private val height: Float = look.px(Design.Size.stripMic),
    corner: Float = Design.Size.stripMic / 2, hasShadow: Boolean = true,
) : Drawable() {
    /** Of the fill. */
    var color: Int
        get() = fill.color
        set(value) {
            fill.color = value
            invalidateSelf()
        }

    private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        this.color = color
        if (hasShadow) setShadowLayer(look.px(6f), 0f, look.px(4f), look.color(Design.Color.glassShadow))
    }
    private val light = look.color(Design.Color.barGlassEdge)
    private val edge = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = look.px(1f)
    }
    private val corner = look.px(corner)
    private val shape = RectF()

    override fun onBoundsChange(bounds: Rect) {
        shape.set(bounds)
        if (height > 0) shape.inset(0f, maxOf(0f, (shape.height() - height) / 2))
        edge.shader = LinearGradient(0f, shape.top, 0f, shape.bottom, intArrayOf(light, Look.faded(light, 0.2f), Look.faded(light, 0.7f)), null, Shader.TileMode.CLAMP)
    }

    override fun draw(canvas: Canvas) {
        canvas.drawRoundRect(shape, corner, corner, fill)
        val half = edge.strokeWidth / 2
        canvas.drawRoundRect(shape.left + half, shape.top + half, shape.right - half, shape.bottom - half, corner - half, corner - half, edge)
    }

    override fun setAlpha(alpha: Int) = Unit
    override fun setColorFilter(filter: ColorFilter?) = Unit

    @Deprecated("Android asks for it")
    override fun getOpacity() = PixelFormat.TRANSLUCENT
}

/** How glass gives in to a finger. */
fun View.givesIn(isPressed: Boolean, to: Float = 0.9f) {
    if (!Look.moves) return
    val size = if (isPressed) to else 1f
    animate().scaleX(size).scaleY(size).setDuration(if (isPressed) 90 else 220).setInterpolator(if (isPressed) DecelerateInterpolator() else OvershootInterpolator(2f))
}

/** Shown or gone. It grows out of its place when it comes. */
fun View.comes(shows: Boolean) {
    if (shows == isVisible) return
    isShown(shows)
    animate().cancel()
    val moves = shows && isAttachedToWindow && Look.moves
    alpha = if (moves) 0f else 1f
    scaleX = if (moves) 0.6f else 1f
    scaleY = scaleX
    if (moves) animate().alpha(1f).scaleX(1f).scaleY(1f).setDuration(300).setInterpolator(OvershootInterpolator(1f))
}
