package com.bivav.micdrop

import android.content.res.ColorStateList
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.drawable.Drawable
import androidx.core.graphics.PathParser
import androidx.core.graphics.withTranslation
import com.bivav.micdrop.core.LinePart
import com.bivav.micdrop.core.generated.LineIcon
import kotlin.math.roundToInt

/**
 * An icon of `shared/design/icons.json`: a line of [stroke] at any size. Nothing is filled but what is chosen: the page in the
 * tab bar, a favourite's star, shift while it is on.
 */
class LineDrawing(icon: LineIcon, private val stroke: Float, isChosen: Boolean = false) {
    private class Piece(val part: LinePart, val drawn: Path) {
        val path = Path()
    }

    private val pieces = icon.parts.map { Piece(it, PathParser.createPathFromPathData(it.data)) }
    private val isChosen = isChosen && icon.canBeChosen
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val clear = PorterDuffXfermode(PorterDuff.Mode.CLEAR)
    private var size = 0f

    init {
        require(!isChosen || icon.canBeChosen) { "$icon has no “chosen” in shared/design/icons.json" }
    }

    /** From the top left, [size] pixels across. */
    fun draw(canvas: Canvas, size: Float, color: Int, opacity: Float = 1f) {
        if (size != this.size) {
            this.size = size
            val scale = Matrix().apply { setScale(size / BOX, size / BOX) }
            for (piece in pieces) piece.drawn.transform(scale, piece.path)
        }
        // On its own first: lines that cross are no darker there, and what is left out is left out of the icon, not of what is below it.
        val alpha = (Color.alpha(color) * opacity).roundToInt()
        val layer = if (isChosen || alpha < 255) canvas.saveLayerAlpha(-stroke, -stroke, size + stroke, size + stroke, alpha) else null
        paint.color = color or (0xFF shl 24) // not in shared/design: how strong it is, is the layer's
        paint.strokeWidth = stroke
        if (isChosen) drawChosen(canvas) else for (piece in pieces) canvas.put(piece, if (piece.part.isDot) Paint.Style.FILL_AND_STROKE else Paint.Style.STROKE)
        layer?.let(canvas::restoreToCount)
    }

    private fun drawChosen(canvas: Canvas) {
        for (piece in pieces) if (piece.part.chosen == LinePart.Chosen.FILL) canvas.put(piece, Paint.Style.FILL_AND_STROKE)
        for (piece in pieces) if (piece.part.chosen == LinePart.Chosen.LINE) canvas.put(piece, Paint.Style.STROKE)
        for (piece in pieces) when (piece.part.chosen) {
            LinePart.Chosen.CUT -> canvas.put(piece, Paint.Style.STROKE, clears = true)
            LinePart.Chosen.HOLE -> canvas.put(piece, Paint.Style.FILL, clears = true)
            LinePart.Chosen.RING -> {
                canvas.put(piece, Paint.Style.FILL, clears = true)
                canvas.put(piece, Paint.Style.STROKE)
            }
            LinePart.Chosen.FILL, LinePart.Chosen.LINE, null -> Unit
        }
    }

    private fun Canvas.put(piece: Piece, style: Paint.Style, clears: Boolean = false) {
        paint.style = style
        paint.xfermode = if (clears) clear else null
        drawPath(piece.path, paint)
    }

    private companion object {
        const val BOX = 24f
    }
}

/** Only some have a drawing for it. */
val LineIcon.canBeChosen: Boolean get() = parts.any { it.chosen != null }

/** The same for views: [size] pixels across, and in the colour of its tint. */
class LineDrawable(icon: LineIcon, private val size: Int, stroke: Float, private var color: Int, isChosen: Boolean = false) : Drawable() {
    private val drawing = LineDrawing(icon, stroke, isChosen)
    private var opacity = 1f

    init {
        setBounds(0, 0, size, size)
    }

    override fun getIntrinsicWidth() = size
    override fun getIntrinsicHeight() = size

    override fun draw(canvas: Canvas) = canvas.withTranslation(bounds.left.toFloat(), bounds.top.toFloat()) {
        drawing.draw(this, bounds.width().toFloat(), color, opacity)
    }

    override fun setTintList(tint: ColorStateList?) {
        color = tint?.defaultColor ?: return
        invalidateSelf()
    }

    override fun setAlpha(alpha: Int) {
        opacity = alpha / 255f
        invalidateSelf()
    }

    override fun getAlpha() = (opacity * 255).roundToInt()
    override fun setColorFilter(filter: ColorFilter?) = Unit

    @Deprecated("Android asks for it")
    override fun getOpacity() = PixelFormat.TRANSLUCENT
}
