package com.bivav.micdrop.app

import android.graphics.Canvas
import android.graphics.Color
import androidx.core.graphics.ColorUtils
import android.graphics.Paint
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bivav.micdrop.core.generated.Design
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** Points with a colour each, and what is between them: the graphics chip mixes it. */
private class Sheet(val columns: Int, val rows: Int) {
    /** x and y of each, line by line. */
    val corners = FloatArray((columns + 1) * (rows + 1) * 2)
    val colors = IntArray((columns + 1) * (rows + 1))
    private val paint = Paint().apply {
        color = Color.WHITE // the colours stay as they are
        isDither = true
    }
    private val triangles = ShortArray(columns * rows * 6).also { all ->
        var at = 0
        for (row in 0 until rows) for (column in 0 until columns) {
            val a = row * (columns + 1) + column
            for (corner in intArrayOf(a, a + 1, a + columns + 1, a + 1, a + columns + 2, a + columns + 1)) all[at++] = corner.toShort()
        }
    }

    /** Which one it is, and how far to the right and down, 0..1. */
    inline fun each(act: (at: Int, across: Float, down: Float) -> Unit) {
        var at = 0
        for (row in 0..rows) for (column in 0..columns) act(at++, column.toFloat() / columns, row.toFloat() / rows)
    }

    fun draw(canvas: Canvas) =
        canvas.drawVertices(Canvas.VertexMode.TRIANGLES, corners.size, corners, 0, null, 0, colors, 0, triangles, 0, triangles.size, paint)
}

/** Three times four points that drift, and the soft light between them. Which colour is where in the sheet never changes. */
private class Light(cool: Int, base: Int, warm: Int, glow: Int) {
    private val sheet = Sheet(COLUMNS * FINE, ROWS * FINE)
    private val x = FloatArray(12) { (it % 3) / 2f }
    private val y = FloatArray(12) { if (it > 8) 1f else 0f }

    init {
        val colors = intArrayOf(cool, base, warm, base, glow, base, warm, base, cool, base, base, base)
        sheet.each { at, across, down ->
            val column = min((across * COLUMNS).toInt(), COLUMNS - 1)
            val row = min((down * ROWS).toInt(), ROWS - 1)
            val u = across * COLUMNS - column
            val v = down * ROWS - row
            val a = row * 3 + column
            val softU = u * u * (3 - 2 * u)
            val softV = v * v * (3 - 2 * v)
            sheet.colors[at] = ColorUtils.blendARGB(ColorUtils.blendARGB(colors[a], colors[a + 1], softU), ColorUtils.blendARGB(colors[a + 3], colors[a + 4], softU), softV)
        }
    }

    fun draw(canvas: Canvas, t: Double, left: Float, top: Float, wide: Float, high: Float) {
        fun wave(middle: Float, far: Float, t: Double) = middle + far * sin(t).toFloat()
        y[3] = wave(0.26f, 0.05f, t * 0.31)
        x[4] = wave(0.5f, 0.12f, t * 0.23)
        y[4] = wave(0.26f, 0.05f, t * 0.27 + 1)
        y[5] = wave(0.3f, 0.06f, t * 0.29 + 2)
        y[6] = wave(0.58f, 0.05f, t * 0.25 + 3)
        x[7] = wave(0.5f, 0.14f, t * 0.19 + 4)
        y[7] = wave(0.56f, 0.05f, t * 0.21)
        y[8] = wave(0.54f, 0.05f, t * 0.33)
        sheet.each { at, across, down ->
            val column = min((across * COLUMNS).toInt(), COLUMNS - 1)
            val row = min((down * ROWS).toInt(), ROWS - 1)
            val u = across * COLUMNS - column
            val v = down * ROWS - row
            val a = row * 3 + column
            sheet.corners[at * 2] = left + mix(mix(x[a], x[a + 1], u), mix(x[a + 3], x[a + 4], u), v) * wide
            sheet.corners[at * 2 + 1] = top + mix(mix(y[a], y[a + 1], u), mix(y[a + 3], y[a + 4], u), v) * high
        }
        sheet.draw(canvas)
    }

    private companion object {
        const val COLUMNS = 2
        const val ROWS = 3
        const val FINE = 10
    }
}

/** Behind Home: soft light that drifts, and goes the other way when the phone is turned, because it is far away. [below]: how far it goes on under the page. */
@Composable
fun StageLight(below: Dp = 0.dp) {
    val base = Design.Color.stage.shown.toArgb()
    val glow = Design.Color.stageGlow.shown.toArgb()
    val warm = Design.Color.stageWarm.shown.toArgb()
    val cool = Design.Color.stageCool.shown.toArgb()
    val turning = LocalTurning.current
    val clock = LocalPageClock.current
    val light = remember(base, glow, warm, cool) { Light(cool, base, warm, glow) }
    androidx.compose.foundation.Canvas(Modifier.fillMaxSize()) {
        val edge = 40.dp.toPx()
        val left = -edge - (turning?.x ?: 0f) * 22.dp.toPx()
        val top = -edge - (turning?.y ?: 0f) * 22.dp.toPx() * 0.8f
        val time = (clock?.time ?: 0.0) % 3600
        drawIntoCanvas { light.draw(it.nativeCanvas, time, left, top, size.width + 2 * edge, size.height + below.toPx() + 2 * edge) }
    }
}

private fun mix(a: Float, b: Float, part: Float) = a + (b - a) * part

/** The spotlight on Mochi, and the pool of light on the [floor] where it lands. [size]: half of Mochi's width. */
@Composable
fun Modifier.spotlight(size: Dp, floor: Dp): Modifier {
    val color = Design.Color.beam.shown
    val turning = LocalTurning.current
    val sheet = remember { Sheet(36, 24) }
    return drawWithCache {
        val unit = size.toPx()
        val ground = floor.toPx()
        val above = 120.dp.toPx()
        val soft = 26.dp.toPx()
        val middle = this.size.width / 2
        val argb = color.toArgb()
        val half = unit * 3f + 3 * soft
        // A beam that gets wider, with edges as soft as a blur makes them. When the phone is turned, it moves as it is
        sheet.each { at, across, down ->
            val y = down * (ground + above + 2 * soft) - 2 * soft // from where it begins
            val part = (y / (ground + above)).coerceIn(0f, 1f)
            val x = (across * 2 - 1) * half
            val edge = unit * mix(1.2f, 3f, part)
            val alpha = (1 - part) * upTo(y / soft) * (upTo((edge - x) / soft) - upTo((-edge - x) / soft))
            sheet.corners[at * 2] = middle + x
            sheet.corners[at * 2 + 1] = y - above
            sheet.colors[at] = argb and 0xFFFFFF or ((color.alpha * alpha * 255).toInt().coerceIn(0, 255) shl 24) // not in shared/design: the bits of its colour
        }
        onDrawBehind {
            fun moved(far: Dp) = Offset((turning?.x ?: 0f) * far.toPx(), (turning?.y ?: 0f) * far.toPx() * 0.8f)
            val beam = moved((-16).dp)
            translate(beam.x, beam.y) { drawIntoCanvas { sheet.draw(it.nativeCanvas) } }
            val pool = Offset(middle, ground) + moved((-6).dp)
            val far = unit * 2.7f
            scale(1f, 0.2f, pool) { drawCircle(Brush.radialGradient(listOf(color, color.copy(alpha = 0f)), pool, far), far, pool) }
        }
    }
}

/** How much of a bell curve lies to the left of [x]. */
private fun upTo(x: Float): Float = (0.5 * (1 + (if (x < 0) -1 else 1) * sqrt(1 - exp(-2 / PI * abs(x) * abs(x))))).toFloat()
