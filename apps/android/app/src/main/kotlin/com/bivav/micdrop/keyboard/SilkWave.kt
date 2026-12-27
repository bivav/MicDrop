package com.bivav.micdrop.keyboard

import android.graphics.BlendMode
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.mochi.WaveMotion
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.pow
import kotlin.math.sin

/**
 * The Mac's wave, in pink, the same as in the iPhone's SilkWave.swift: three see-through ribbons that twist around a bright
 * thread. Each sound begins in the middle.
 */
class SilkWave(private val look: Look, private val motion: WaveMotion) {
    /** Waves, speed, start and size of a ribbon, how far its other edge is turned, and its colours from left to right. */
    private class Ribbon(val waves: Double, val speed: Double, val start: Double, val size: Double, val twist: Double, vararg val tones: Int)

    private val ribbons = listOf(
        Ribbon(1.15, 0.72, 0.4, 0.92, 1.5, 0, 1, 0),
        Ribbon(1.55, -0.9, 2.3, 0.78, 1.2, 1, 0, 2),
        Ribbon(1.3, 1.1, 4.1, 0.86, 0.9, 2, 1, 2),
    )
    private val thread = Ribbon(1.4, 1.0, 0.0, 0.6, 0.0)

    private val width = look.px(Design.Size.micWave)
    private val height = look.px(Design.Size.micWaveHeight)
    private val tones = listOf(Design.Color.silkDeep, Design.Color.silkMiddle, Design.Color.silkSoft).map { look.color(it) }
    private val blend = if (look.isDark) BlendMode.PLUS else BlendMode.MULTIPLY

    private val fills = ribbons.map { r -> paint(r.tones.map { Look.faded(tones[it], if (look.isDark) 0.42f else 0.30f) }).apply { blendMode = blend } }
    private val edges = ribbons.map { r ->
        val own = r.tones.map { tones[it] }
        paint(listOf(Look.faded(own[0], 0f)) + own.map { Look.faded(it, 0.75f) } + Look.faded(own[2], 0f), line = 0.8f).apply { blendMode = blend }
    }
    private val glow = paint(listOf(0f, if (look.isDark) 0.5f else 0.35f, 0f).map { Look.faded(tones[2], it) }, line = 2.7f).apply {
        setShadowLayer(look.px(6f), 0f, 0f, Look.faded(tones[1], 0.5f))
    }
    private val bright = look.color(Design.Color.silkThread).let { bright ->
        val ends = if (look.isDark) tones[2] else bright
        paint(listOf(Look.faded(ends, 0f), Look.faded(ends, 0.7f), bright, Look.faded(ends, 0.7f), Look.faded(ends, 0f)), line = 1.5f)
    }

    private val heights = DoubleArray(STEPS + 1)
    private val path = Path()

    private fun paint(colors: List<Int>, line: Float? = null) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        shader = LinearGradient(0f, 0f, width, 0f, colors.toIntArray(), null, Shader.TileMode.CLAMP)
        if (line == null) return@apply
        style = Paint.Style.STROKE
        strokeWidth = look.px(line)
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }

    /** From the top left of its place. [opacity]: 0 to 1. */
    fun draw(canvas: Canvas, opacity: Float) {
        val isStill = !Look.moves
        val phase = if (isStill) 0.9 else motion.phase * 1.3
        for (i in 0..STEPS) {
            val side = abs(i.toDouble() / STEPS - 0.5) * 2
            val loud = if (isStill) 0.55 else motion.level(side * side * 0.3)
            heights[i] = (height / 2 - look.px(1f)) * (1 - side * side).pow(1.7) * (0.07 + 0.93 * loud)
        }
        fun add(ribbon: Ribbon, steps: IntProgression, turned: Double = 0.0, part: Double = 1.0) {
            for (i in steps) {
                val along = i.toDouble() / STEPS
                val x = (width * along).toFloat()
                val y = (height / 2 + heights[i] * ribbon.size * part *
                    sin((along - 0.5) * 2 * PI * ribbon.waves + phase * ribbon.speed + ribbon.start + turned)).toFloat()
                if (path.isEmpty) path.moveTo(x, y) else path.lineTo(x, y)
            }
        }
        fun paint(paint: Paint) {
            paint.alpha = (255 * opacity).toInt()
            canvas.drawPath(path, paint)
        }
        for ((i, ribbon) in ribbons.withIndex()) {
            path.rewind()
            add(ribbon, 0..STEPS)
            paint(edges[i])
            add(ribbon, STEPS downTo 0, turned = ribbon.twist, part = 0.45)
            path.close()
            paint(fills[i])
        }
        path.rewind()
        add(thread, 0..STEPS)
        paint(glow)
        paint(bright)
    }

    private companion object {
        const val STEPS = 44
    }
}
