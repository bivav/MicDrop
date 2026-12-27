package com.bivav.micdrop.app

import android.graphics.Canvas
import android.graphics.Color
import androidx.core.graphics.ColorUtils
import android.graphics.Paint
import androidx.compose.animation.core.withInfiniteAnimationFrameNanos
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.mochi.MochiView
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import kotlinx.coroutines.delay

/** Points with a colour each, and what is between them: the graphics chip mixes it. */
private class Sheet(private val columns: Int, private val rows: Int) {
    private val corners = FloatArray((columns + 1) * (rows + 1) * 2)
    private val colors = IntArray((columns + 1) * (rows + 1))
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

    /** [point] gets how far to the right and down it is, 0..1, and tells the place and the colour. */
    fun draw(canvas: Canvas, point: (Float, Float, (Float, Float, Int) -> Unit) -> Unit) {
        var at = 0
        for (row in 0..rows) for (column in 0..columns) {
            point(column.toFloat() / columns, row.toFloat() / rows) { x, y, color ->
                corners[at * 2] = x
                corners[at * 2 + 1] = y
                colors[at] = color
            }
            at++
        }
        canvas.drawVertices(Canvas.VertexMode.TRIANGLES, corners.size, corners, 0, null, 0, colors, 0, triangles, 0, triangles.size, paint)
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
    var time by remember { mutableDoubleStateOf(0.0) }
    val owner = LocalLifecycleOwner.current
    LaunchedEffect(owner) {
        owner.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            while (!MochiView.isStill) {
                withInfiniteAnimationFrameNanos { time = it / 1e9 % 3600 }
                delay(40) // it is slow, and needs few pictures
            }
        }
    }
    val sheet = remember { Sheet(COLUMNS * FINE, ROWS * FINE) }
    val x = remember { FloatArray(12) }
    val y = remember { FloatArray(12) }
    val colors = remember(base, glow, warm, cool) { intArrayOf(cool, base, warm, base, glow, base, warm, base, cool, base, base, base) }
    androidx.compose.foundation.Canvas(Modifier.fillMaxSize()) {
        fun wave(middle: Float, far: Float, t: Double) = middle + far * sin(t).toFloat()
        val t = time
        for (i in 0 until 12) x[i] = (i % 3) / 2f
        for (i in 0..2) y[i] = 0f
        y[3] = wave(0.26f, 0.05f, t * 0.31)
        x[4] = wave(0.5f, 0.12f, t * 0.23)
        y[4] = wave(0.26f, 0.05f, t * 0.27 + 1)
        y[5] = wave(0.3f, 0.06f, t * 0.29 + 2)
        y[6] = wave(0.58f, 0.05f, t * 0.25 + 3)
        x[7] = wave(0.5f, 0.14f, t * 0.19 + 4)
        y[7] = wave(0.56f, 0.05f, t * 0.21)
        y[8] = wave(0.54f, 0.05f, t * 0.33)
        for (i in 9..11) y[i] = 1f
        val edge = 40.dp.toPx()
        val wide = size.width + 2 * edge
        val high = size.height + below.toPx() + 2 * edge
        val left = -edge - (turning?.x ?: 0f) * 22.dp.toPx()
        val top = -edge - (turning?.y ?: 0f) * 22.dp.toPx() * 0.8f
        drawIntoCanvas { canvas ->
            sheet.draw(canvas.nativeCanvas) { across, down, put ->
                val column = min((across * COLUMNS).toInt(), COLUMNS - 1)
                val row = min((down * ROWS).toInt(), ROWS - 1)
                val u = across * COLUMNS - column
                val v = down * ROWS - row
                val a = row * 3 + column
                fun between(of: FloatArray) = mix(mix(of[a], of[a + 1], u), mix(of[a + 3], of[a + 4], u), v)
                val softU = u * u * (3 - 2 * u)
                val softV = v * v * (3 - 2 * v)
                put(
                    left + between(x) * wide, top + between(y) * high,
                    ColorUtils.blendARGB(ColorUtils.blendARGB(colors[a], colors[a + 1], softU), ColorUtils.blendARGB(colors[a + 3], colors[a + 4], softU), softV),
                )
            }
        }
    }
}

private const val COLUMNS = 2
private const val ROWS = 3
private const val FINE = 10

private fun mix(a: Float, b: Float, part: Float) = a + (b - a) * part

/** The spotlight on Mochi, and the pool of light on the [floor] where it lands. [size]: half of Mochi's width. */
@Composable
fun Modifier.spotlight(size: Dp, floor: Dp): Modifier {
    val color = Design.Color.beam.shown
    val turning = LocalTurning.current
    val sheet = remember { Sheet(36, 24) }
    return drawBehind {
        val unit = size.toPx()
        val ground = floor.toPx()
        val above = 120.dp.toPx()
        val soft = 26.dp.toPx()
        val middle = this.size.width / 2
        val argb = color.toArgb()
        fun moved(far: Dp) = Offset((turning?.x ?: 0f) * far.toPx(), (turning?.y ?: 0f) * far.toPx() * 0.8f)
        val beam = moved((-16).dp)
        val half = unit * 3f + 3 * soft
        drawIntoCanvas { canvas ->
            sheet.draw(canvas.nativeCanvas) { across, down, put ->
                // A beam that gets wider, with edges as soft as a blur makes them
                val y = down * (ground + above + 2 * soft) - 2 * soft // from where it begins
                val part = (y / (ground + above)).coerceIn(0f, 1f)
                val x = (across * 2 - 1) * half
                val edge = unit * mix(1.2f, 3f, part)
                val alpha = (1 - part) * upTo(y / soft) * (upTo((edge - x) / soft) - upTo((-edge - x) / soft))
                put(middle + beam.x + x, y - above + beam.y, argb and 0xFFFFFF or ((color.alpha * alpha * 255).toInt().coerceIn(0, 255) shl 24)) // not in shared/design: the bits of its colour
            }
        }
        val pool = Offset(middle, ground) + moved((-6).dp)
        val far = unit * 2.7f
        scale(1f, 0.2f, pool) { drawCircle(Brush.radialGradient(listOf(color, color.copy(alpha = 0f)), pool, far), far, pool) }
    }
}

/** How much of a bell curve lies to the left of [x]. */
private fun upTo(x: Float): Float = (0.5 * (1 + (if (x < 0) -1 else 1) * sqrt(1 - exp(-2 / PI * abs(x) * abs(x))))).toFloat()
