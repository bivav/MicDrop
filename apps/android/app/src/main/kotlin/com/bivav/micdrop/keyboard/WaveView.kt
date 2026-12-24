package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Shader
import android.os.SystemClock
import android.view.View
import androidx.core.graphics.withTranslation
import com.bivav.micdrop.core.generated.Design
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.sin

/**
 * Thin strands of light that roll across the voice screen like slow sea swells. The voice raises them, slowly, the way
 * the sea gets rougher. While the message is written they calm down, and stars and a glint travel along them.
 */
@SuppressLint("ViewConstructor")
class WaveView(private val look: Look) : View(look.context) {
    enum class Phase { RESTING, LISTENING, WRITING }

    private class Strand(
        /** Share of the full swing. */
        val height: Float,
        /** Waves across the width. */
        val waves: Double,
        /** Radians per second. */
        val speed: Double,
        val offset: Double,
        val width: Float,
        val opacity: Float,
        /** How fast it follows the voice. */
        val response: Float,
    )

    var phase = Phase.RESTING
        set(value) {
            field = value
            invalidate()
        }

    /** 0 to 1. */
    var voice = 0f

    /** For pictures: the wave as it looks this many seconds in, with every easing finished. */
    var heldAt: Double? = null

    private val phases = DoubleArray(strands.size)
    private val heights = FloatArray(strands.size) { 0.06f }
    private var easedVoice = 0f
    private var writing = 0f
    private var last = 0.0

    private val colors = if (look.isDark) intArrayOf(gray(1f), gray(0.84f), gray(0.68f), gray(0.55f))
    else intArrayOf(gray(0.07f), gray(0.24f), gray(0.38f), gray(0.5f))
    private val paths = strands.map { Path() }
    private val star = Path()
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val glow = Paint(line).apply { strokeCap = Paint.Cap.BUTT }
    private val spot = Paint(Paint.ANTI_ALIAS_FLAG)

    /** Made once per size: a shader is costly to make. */
    private var fades: List<Shader> = emptyList()
    private var glowFades: List<Shader> = emptyList()

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) =
        setMeasuredDimension(MeasureSpec.getSize(widthMeasureSpec), minOf(MeasureSpec.getSize(heightMeasureSpec), look.round(Design.Size.voiceWave)))

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        fun fade(color: Int, opacity: Float) = LinearGradient(
            0f, 0f, w.toFloat(), 0f,
            listOf(0f, 0.25f, 1f, 1f, 0.25f, 0f).map { share -> Look.faded(color, opacity * share) }.toIntArray(),
            floatArrayOf(0.02f, 0.16f, 0.36f, 0.64f, 0.84f, 0.98f), Shader.TileMode.CLAMP,
        )
        fades = strands.mapIndexed { i, strand -> fade(colors[i], strand.opacity) }
        glowFades = strands.mapIndexed { i, strand -> fade(colors[i], strand.opacity * (if (look.isDark) 0.55f else 0.25f) * GLOW_SHARE) }
    }

    override fun onDraw(canvas: Canvas) {
        if (width < 2 || height < 2) return
        val held = heldAt
        val time = held ?: (SystemClock.uptimeMillis() / 1000.0)
        if (held != null) hold(held) else ease(time)

        drawBloom(canvas)
        for ((i, path) in paths.withIndex()) trace(path, i, time)
        for ((i, strand) in strands.withIndex()) {
            glow.shader = glowFades[i]
            for (reach in GLOW) {
                glow.strokeWidth = look.px(strand.width * 2.5f + reach)
                canvas.drawPath(paths[i], glow)
            }
        }
        // The brightest on top.
        for (i in strands.indices.reversed()) {
            line.strokeWidth = look.px(strands[i].width)
            line.shader = fades[i]
            canvas.drawPath(paths[i], line)
        }
        if (writing > 0.01f) {
            drawStars(canvas, time)
            drawGlint(canvas, time)
        }
        if (held == null && Look.moves) postInvalidateOnAnimation()
    }

    private fun target() = when (phase) {
        Phase.RESTING -> 0.14f
        Phase.LISTENING -> 0.16f + 0.84f * easedVoice
        Phase.WRITING -> 0.1f
    }

    /** Moves everything towards where it belongs. */
    private fun ease(time: Double) {
        val passed = if (last == 0.0 || !Look.moves) 1.0 else (time - last).coerceIn(0.0, 0.05)
        last = time
        fun eased(value: Float, target: Float, rate: Float) = value + (target - value) * (1 - exp(-passed * rate)).toFloat()
        // Rises at once with the voice and settles slowly, so it follows speech without flicker.
        val loudness = if (phase == Phase.LISTENING) voice else 0f
        easedVoice = eased(easedVoice, loudness, if (loudness > easedVoice) 9f else 2.3f)
        writing = eased(writing, if (phase == Phase.WRITING) 1f else 0f, 4f)
        val target = target()
        for ((i, strand) in strands.withIndex()) {
            phases[i] += passed * strand.speed * (1 + easedVoice)
            heights[i] = eased(heights[i], target, strand.response * if (target > heights[i]) 2f else 0.9f)
        }
    }

    private fun hold(time: Double) {
        easedVoice = if (phase == Phase.LISTENING) voice else 0f
        writing = if (phase == Phase.WRITING) 1f else 0f
        for ((i, strand) in strands.withIndex()) {
            phases[i] = strand.speed * (time + 1 + easedVoice) // where the iPhone's pictures have them
            heights[i] = target()
        }
    }

    private fun strandY(i: Int, x: Float, time: Double): Float {
        val strand = strands[i]
        val u = (x / width).toDouble()
        // Tallest in the middle, but still rolling at the faded edges.
        val envelope = 0.35 + 0.65 * sin(PI * u).coerceAtLeast(0.0).pow(1.2)
        // A very slow change along each swell keeps it from looking mechanical.
        val swell = 0.8 + 0.2 * sin(2 * PI * 0.5 * u - time * 0.25 + strand.offset * 2)
        val wave = sin(2 * PI * strand.waves * u - phases[i] - strand.offset)
        return height / 2f - (height * 0.4f * strand.height * heights[i] * envelope * swell * wave).toFloat()
    }

    private fun trace(path: Path, i: Int, time: Double) {
        path.rewind()
        val step = look.px(4f)
        var x = 0f
        path.moveTo(0f, strandY(i, 0f, time))
        while (x < width) {
            x += step
            path.lineTo(x, strandY(i, x, time))
        }
    }

    /** A faint light behind the centre, brighter with the voice. */
    private fun drawBloom(canvas: Canvas) {
        val radius = width * 0.34f
        val strength = (0.05f + 0.22f * easedVoice + 0.06f * writing) * if (look.isDark) 0.7f else 0.25f
        spot.shader = RadialGradient(
            0f, 0f, radius,
            intArrayOf(Look.faded(colors[1], strength), Look.faded(colors[1], strength * 0.35f), Look.faded(colors[1], 0f)),
            floatArrayOf(0f, 0.55f, 1f), Shader.TileMode.CLAMP,
        )
        canvas.withTranslation(width / 2f, height / 2f) {
            scale(1f, minOf(1f, height * 0.5f / radius))
            drawCircle(0f, 0f, radius, spot)
        }
        spot.shader = null
    }

    /** They twinkle along the brightest strand, each time somewhere else. */
    private fun drawStars(canvas: Canvas, time: Double) {
        fun random(n: Double): Double = (sin(n * 12.9898) * 43758.5453).let { it - floor(it) }
        for (k in 0..3) {
            val cycle = time / 1.6 + k / 4.0
            val n = floor(cycle)
            val twinkle = sin(PI * (cycle - n)).pow(2).toFloat()
            val x = width * (0.2 + 0.6 * random(n * 7 + k)).toFloat()
            val y = strandY(0, x, time) - look.px((6 + 10 * random(n * 3 + k + 0.5)).toFloat())
            val radius = look.px((2.5f + 4.5f * twinkle) * if (k == 0) 1.25f else 1f)
            val opacity = twinkle * writing
            spot.color = Look.faded(colors[0], opacity * 0.09f)
            for (reach in STAR_GLOW) canvas.drawCircle(x, y, radius * reach, spot)
            spot.color = Look.faded(colors[0], opacity)
            canvas.drawPath(starAt(x, y, radius), spot)
        }
    }

    private fun starAt(x: Float, y: Float, r: Float) = star.apply {
        val k = r * 0.26f
        rewind()
        moveTo(x, y - r)
        quadTo(x + k, y - k, x + r, y)
        quadTo(x + k, y + k, x, y + r)
        quadTo(x - k, y + k, x - r, y)
        quadTo(x - k, y - k, x, y - r)
    }

    private fun drawGlint(canvas: Canvas, time: Double) {
        val place = ((time * 0.35) % 1 * 1.3 - 0.15).toFloat()
        val bright = Look.faded(gray(1f), 0.9f * writing * if (look.isDark) 1f else 0.6f)
        line.strokeWidth = look.px(2f)
        line.shader = LinearGradient(width * (place - 0.1f), 0f, width * (place + 0.1f), 0f, intArrayOf(0xFFFFFF, bright, 0xFFFFFF), null, Shader.TileMode.CLAMP)
        canvas.drawPath(paths[0], line)
    }

    companion object {
        private val strands = listOf(
            Strand(1f, 1.4, 2.2, 0.4, 1.5f, 0.95f, 3.6f),
            Strand(0.8f, 1.7, 2.09, 1.7, 1.1f, 0.7f, 3f),
            Strand(0.65f, 1.1, 1.1, 3.0, 1f, 0.55f, 2.6f),
            Strand(0.5f, 2.0, 2.75, 4.4, 0.9f, 0.45f, 2.2f),
        )

        /** A blur has to be worked out again for every frame. Wider and wider faint strokes look the same and cost little. */
        private val GLOW = floatArrayOf(0.5f, 3f, 6f, 9f, 12f)
        private const val GLOW_SHARE = 0.13f
        private val STAR_GLOW = floatArrayOf(0.7f, 1f, 1.3f)

        /** In decibels. Room noise is silence, so only speech raises the wave. */
        private const val QUIET = -40f
        private const val LOUD = -16f

        private fun gray(white: Float) = (white * 255).toInt().let { 0xFF000000.toInt() or (it shl 16) or (it shl 8) or it }

        /** 0 to 1, from the last few loudness values. */
        fun strength(levels: List<Float>): Float {
            val mean = levels.takeLast(4).average().toFloat()
            return if (mean <= 0) 0f else ((20 * log10(mean) - QUIET) / (LOUD - QUIET)).coerceIn(0f, 1f)
        }
    }
}
