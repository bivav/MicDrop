package com.bivav.micdrop.keyboard

import android.animation.ValueAnimator
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import androidx.core.graphics.ColorUtils
import androidx.core.graphics.withClip
import androidx.core.graphics.withRotation
import androidx.core.graphics.withTranslation
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Design
import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.tan

/**
 * ✕ · Raw · Balanced · Polish as it is drawn: one drop of glass that comes out of the star or the pill, parts into the four, and
 * goes back the same way. What can be tapped is [StyleRowView]. It draws from the left end of the row, and calls [changed] when it
 * has to be drawn again. The numbers are the iPhone's (`StyleSwitch.swift`).
 */
class StyleDrop(private val look: Look, private val changed: () -> Unit) {
    /** What it comes out of, and goes back to. */
    enum class Closed { PILL, STAR }

    /** Where those are, from the left end of the row, and where the word on the pill begins. */
    class Places(val pillWidth: Float, val pillWord: Float, val star: Float)

    /** A number on its way. It sets out when it is drawn next, so a slow first picture takes nothing away from the movement. */
    private class Moving(now: Float = 0f) {
        var now = now
            private set
        var goal = now
            private set
        private var from = now
        private var since: Long? = null
        private var spring: Spring? = null
        val isMoving get() = spring != null

        fun goes(to: Float, with: Spring?) {
            if (with == null) {
                now = to
                goal = to
                spring = null
            } else if (to != goal) {
                from = now
                goal = to
                since = null
                spring = with
            }
        }

        fun step(time: Long) {
            val spring = spring ?: return
            val start = since ?: time.also { since = it }
            val done = (time - start) / (spring.milliseconds * ValueAnimator.getDurationScale())
            if (done < 1) now = from + (goal - from) * spring.getInterpolation(done) else {
                now = goal
                this.spring = null
            }
        }
    }

    private inner class Word(val style: WritingStyle) {
        val title = style.title
        val length = ink.measureText(title)
        var number = ""
        val numbered = Moving()
        val width = Moving(widthWith(""))

        fun widthWith(number: String) = maxOf(ceil(length + ink.measureText(number)) + 2 * beside, look.round(Design.Size.touchTarget).toFloat())
    }

    private val gap = look.round(Design.Size.chipGap).toFloat()
    private val beside = look.round(11f).toFloat()
    private val high = look.round(Design.Size.stripMic).toFloat()
    private val softEnd = look.px(5f)
    private val ink = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
        textSize = look.px(Design.Size.stripButtonText)
        typeface = Look.semibold
    }
    private val baseline = ink.fontMetricsInt.run { (high.toInt() - (bottom - top)) / 2 - top }.toFloat()
    private val glass = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = look.color(Design.Color.barGlass)
        setShadowLayer(look.px(6f), 0f, look.px(4f), look.color(Design.Color.glassShadow))
    }
    private val edge = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        val light = look.color(Design.Color.barGlassEdge)
        style = Paint.Style.STROKE
        strokeWidth = look.px(1f)
        shader = LinearGradient(0f, 0f, 0f, high, intArrayOf(light, Look.faded(light, 0.2f), Look.faded(light, 0.7f)), null, Shader.TileMode.CLAMP)
    }
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = look.color(Design.Color.accent) }
    private val spark = Spark(look)
    private val light = RunningLight { changed() }

    private val words = WritingStyle.entries.map { Word(it) }
    /** Closed it says this one. */
    private var shown = WritingStyle.BALANCED
    private var chosen: WritingStyle? = null
    private var closed = Closed.PILL
    /** 0 is closed, 1 open. */
    private val open = Moving()
    private val markLeft = Moving()
    private val markRight = Moving()
    private val markSize = Moving()
    private val busy = Moving()
    private val all = listOf(open, markLeft, markRight, markSize, busy) + words.flatMap { listOf(it.numbered, it.width) }
    private var closing: (() -> Unit)? = null
    private var closingSince: Long? = null

    /** Whether there is anything to draw. */
    var isThere = false
        private set

    /** The glass, as it was drawn last, from its own left end, which was at [left] of the row. */
    val shape = Path()
    var left = 0f
        private set
    private val edgeShape = Path()
    private val markShape = Path()

    /** What fills the one that is chosen, once the row is open. */
    val mark get() = RectF(markLeft.now, 0f, markRight.now, high)

    /** Of the open row, when nothing moves. */
    val width get() = high + words.sumOf { (gap + it.width.goal).toDouble() }.toFloat()

    fun widthOf(style: WritingStyle) = words[style.ordinal].width.goal.toInt()

    /** What the row shows from now on. [shown]: the style on the pill. */
    fun show(row: StyleRow, shown: WritingStyle, moves: Boolean) {
        val spring = GLASS.takeIf { moves }
        this.shown = shown
        for (word in words) {
            val count = row.versions[word.style]?.size ?: 0
            if (count > 1) word.number = raised(count)
            word.numbered.goes(if (count > 1) 1f else 0f, spring)
            word.width.goes(word.widthWith(if (count > 1) word.number else ""), spring)
        }
        chosen = row.way
        busy.goes(if (row.isWorking) 1f else 0f, spring)
        light.isOn = row.isWorking && row.way != null
        // Nothing is chosen yet: it will come from the one on the pill.
        val at = words.indexOfFirst { it.style == (row.way ?: shown) }
        val left = high + gap + words.take(at).sumOf { (it.width.goal + gap).toDouble() }.toFloat()
        val right = left + words[at].width.goal
        val way = (left + right - markLeft.goal - markRight.goal) / 2
        val flows = moves && row.way != null && kotlin.math.abs(way) > look.px(20f)
        // The end in front first, the other one follows
        markLeft.goes(left, if (!flows) spring else if (way > 0) BEHIND else IN_FRONT)
        markRight.goes(right, if (!flows) spring else if (way > 0) IN_FRONT else BEHIND)
        markSize.goes(if (row.way == null) 0f else 1f, spring)
        changed()
    }

    /** [from]: null when nothing was there that it could come out of. */
    fun opens(from: Closed?, moves: Boolean) {
        val spring = GLASS.takeIf { moves && from != null }
        if (!isThere) {
            closed = from ?: Closed.STAR
            open.goes(0f, null)
            if (spring != null) {
                val size = markSize.goal
                markSize.goes(0f, null)
                markSize.goes(size, spring)
            }
        }
        isThere = true
        closing = null
        open.goes(1f, spring)
        changed()
    }

    /** [end]: once it is what it goes back to. */
    fun closes(to: Closed?, moves: Boolean, end: () -> Unit) {
        if (!isThere) return end()
        light.isOn = false
        if (to == null || !moves) return gone(end)
        closed = to
        closing = end
        closingSince = null
        open.goes(0f, GLASS)
        busy.goes(0f, GLASS)
        if (to == Closed.PILL) markSize.goes(0f, GLASS)
        changed()
    }

    /** At once, wherever it is. */
    fun stops() {
        light.isOn = false
        closing?.let(::gone)
    }

    private fun gone(end: () -> Unit) {
        isThere = false
        closing = null
        open.goes(0f, null)
        changed()
        end()
    }

    fun draw(canvas: Canvas, time: Long, places: Places) {
        if (!isThere) return
        for (moving in all) moving.step(time)
        val fade = fadeAt(time)
        if (fade > 0) drawAll(canvas, places, fade)
        val end = closing
        if (end != null && (!open.isMoving || fade <= 0)) gone(end) else if (end != null || all.any { it.isMoving }) changed()
    }

    private fun fadeAt(time: Long): Float {
        if (closing == null || closed != Closed.STAR) return 1f
        val since = closingSince ?: time.also { closingSince = it }
        return (1 - ((time - since) / ValueAnimator.getDurationScale() - STAR_AFTER) / STAR_FOR).coerceIn(0f, 1f)
    }

    private fun drawAll(canvas: Canvas, places: Places, fade: Float) {
        val isPill = closed == Closed.PILL
        val part = open.now
        fun between(a: Float, b: Float) = a + (b - a) * part
        val wide = between(if (isPill) places.pillWidth else high, high + words.sumOf { (gap + it.width.now).toDouble() }.toFloat())
        left = if (isPill) 0f else places.star * (1 - part)
        val lefts = FloatArray(words.size)
        var x = high
        for ((i, word) in words.withIndex()) {
            lefts[i] = x + gap
            x += gap + word.width.now
        }
        // So that the word of the pill is where it is on the pill
        val moved = if (isPill) (places.pillWord - lefts[shown.ordinal] - inset(words[shown.ordinal])) * (1 - part) else 0f
        val cuts = floatArrayOf(high + gap / 2, lefts[1] - gap / 2 + moved, lefts[2] - gap / 2 + moved)
        glassAt(shape, wide, cuts, 0f)
        glassAt(edgeShape, wide, cuts, edge.strokeWidth / 2)
        // Words come and go under the sign on the left, and at the end of the glass
        val rests = part == 1f && !open.isMoving
        val from = if (isPill) between(look.px(24f), high) else high
        val to = if (rests) Float.MAX_VALUE else wide

        val isFaded = fade < 1
        if (isFaded) canvas.saveLayerAlpha(left - high, -high, left + wide + high, 2 * high, (255 * fade).toInt())
        canvas.withTranslation(left, 0f) {
            drawPath(shape, glass)
            drawWords(this, lefts, moved, look.color(Design.Color.text), from, to, rests)
            if (markSize.now > 0.01f) {
                val middle = (markLeft.now + markRight.now) / 2 + moved
                val half = (markRight.now - markLeft.now) / 2 * markSize.now
                val tall = high / 2 * markSize.now
                markShape.rewind()
                markShape.addRoundRect(middle - half, high / 2 - tall, middle + half, high / 2 + tall, tall, tall, Path.Direction.CW)
                withClip(shape) {
                    drawPath(markShape, fill)
                    withClip(markShape) { drawWords(this, lefts, moved, look.color(Design.Color.onAccent), from, to, rests) }
                }
            }
            drawPath(edgeShape, edge)
            spark.draw(
                this, x = between(if (isPill) look.px(18f) else high / 2, high / 2), y = high / 2, cross = part.coerceIn(0f, 1f),
                size = if (isPill) 1f else between(Spark.IN_THE_STAR, 1f),
                color = ColorUtils.blendARGB(look.color(Design.Color.text), look.color(Design.Color.secondaryText), part.coerceIn(0f, 1f)),
            )
        }
        if (isFaded) canvas.restore()
    }

    private fun inset(word: Word) = maxOf(beside, (word.widthWith("") - word.length) / 2)

    private fun drawWords(canvas: Canvas, lefts: FloatArray, moved: Float, color: Int, from: Float, to: Float, rests: Boolean) {
        for ((i, word) in words.withIndex()) {
            val isChosen = word.style == chosen
            val x = lefts[i] + inset(word) + moved
            val opacity = if (isChosen) 1f else 1 - 0.6f * busy.now.coerceIn(0f, 1f)
            val length = word.length + if (word.numbered.now > 0) ink.measureText(word.number) else 0f
            if (x > to || x + length < from) continue
            val shines = isChosen && light.isOn
            ink.color = color
            ink.shader = if (rests && !shines) null else LinearGradient(x, 0f, x + length, 0f, IntArray(STOPS + 1) {
                val at = x + length * it / STOPS
                val soft = if (rests) 1f else ((at - from) / softEnd).coerceIn(0f, 1f) * ((to - at) / softEnd).coerceIn(0f, 1f)
                Look.faded(color, opacity * soft * if (shines) light.at(it / STOPS.toFloat()) else 1f)
            }, null, Shader.TileMode.CLAMP)
            if (ink.shader == null) ink.color = Look.faded(color, opacity)
            canvas.drawText(word.title, x, baseline, ink)
            val numbered = word.numbered.now.coerceIn(0f, 1f)
            if (numbered > 0) {
                ink.alpha = (ink.alpha * numbered).toInt()
                canvas.drawText(word.number, x + word.length, baseline, ink)
            }
        }
        ink.shader = null
    }

    /**
     * One long drop that parts at the [cuts]: necks between the pieces get thinner until they let go. [inset]: for the line along its
     * edge.
     */
    private fun glassAt(path: Path, right: Float, cuts: FloatArray, inset: Float) {
        val r = high / 2 - inset
        path.rewind()
        // Only where there is room for a round end on both sides, so a word that comes out is a drop first
        class Piece(val from: Float, val to: Float, val neck: Float)
        val pieces = mutableListOf<Piece>()
        val eight = look.px(8f)
        var from = 0f
        for ((i, cut) in cuts.withIndex()) {
            val a = cut - gap / 2
            val b = cut + gap / 2
            val room = minOf(if (i == 0) eight else a - from - high, right - b - high, eight) / eight
            val part = min(1f, open.now / 0.8f) * maxOf(0f, room)
            if (part <= 0) continue
            pieces += Piece(from, a, part)
            from = b
        }
        pieces += Piece(from, right, 1f)

        // The upper line, from the left: a curve for each round end. The lower one is the same, upside down.
        val upper = mutableListOf<FloatArray>()
        fun arc(x: Float, start: Float, end: Float) { // 0 is up, then to the right
            val k = 4 / 3f * tan((end - start) / 4) * r
            val ax = x + r * sin(start)
            val ay = -r * cos(start)
            val bx = x + r * sin(end)
            val by = -r * cos(end)
            upper += floatArrayOf(ax, ay, ax + k * cos(start), ay + k * sin(start), bx - k * cos(end), by - k * sin(end), bx, by)
        }
        fun close() {
            val middle = high / 2
            path.moveTo(upper.first()[0], middle + upper.first()[1])
            for (c in upper) {
                path.lineTo(c[0], middle + c[1])
                path.cubicTo(c[2], middle + c[3], c[4], middle + c[5], c[6], middle + c[7])
            }
            for (c in upper.asReversed()) {
                path.lineTo(c[6], middle - c[7])
                path.cubicTo(c[4], middle - c[5], c[2], middle - c[3], c[0], middle - c[1])
            }
            path.close()
            upper.clear()
        }
        val quarter = (PI / 2).toFloat()
        var start = -quarter
        for ((i, piece) in pieces.withIndex()) {
            arc(piece.from + inset + r, start, 0f)
            if (i == pieces.lastIndex || piece.neck >= 1) {
                arc(piece.to - inset - r, 0f, quarter)
                close()
                start = -quarter
                continue
            }
            val angle = piece.neck * 1.25f // at 72° the neck is as thin as nothing
            arc(piece.to - inset - r, 0f, angle)
            val (ax, ay) = upper.last().let { it[6] to it[7] }
            val x = piece.to + gap / 2
            val bx = 2 * x - ax
            val turn = min(0f, ay + tan(angle) * (x - ax))
            fun towards(a: Float, b: Float) = a + (b - a) * 2 / 3
            upper += floatArrayOf(ax, ay, towards(ax, x), towards(ay, turn), towards(bx, x), towards(ay, turn), bx, ay)
            start = -angle
        }
    }

    companion object {
        /** Back at the star it goes, while the star comes: after so many milliseconds, and for so many. */
        const val STAR_AFTER = 260L
        const val STAR_FOR = 120L

        /** How the iPhone's glass moves, and the two ends of what is chosen. */
        private val GLASS = Spring(0.42, 0.08)
        private val IN_FRONT = Spring(0.3, 0.12)
        private val BEHIND = Spring(0.46, 0.16)

        private const val STOPS = 16
    }
}

/** 2 is ². */
fun raised(number: Int) = "$number".map { "⁰¹²³⁴⁵⁶⁷⁸⁹"[it - '0'] }.joinToString("")

/** The line around a star with four points, which get thinner and turn until they are the arms of a cross. */
class Spark(look: Look) {
    private val dp = look.px(1f)
    private val path = Path()
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = look.px(Design.Size.iconStroke)
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }

    /** Around ([x], [y]). [cross]: 0 is the star, 1 the cross. */
    fun draw(canvas: Canvas, x: Float, y: Float, cross: Float, size: Float, color: Int) {
        val long = (LONG - cross) * dp * size
        val middle = LONG / 4 * (1 - cross) * dp * size
        val bend = middle + 0.35f * (long - middle)
        path.rewind()
        path.moveTo(0f, -long)
        // From one point in to the middle and out to the next
        for ((cos, sin) in listOf(1f to 0f, 0f to 1f, -1f to 0f, 0f to -1f)) {
            fun x(x: Float, y: Float) = cos * x - sin * y
            fun y(x: Float, y: Float) = sin * x + cos * y
            path.quadTo(x(0.6f * middle, -bend), y(0.6f * middle, -bend), x(middle, -middle), y(middle, -middle))
            path.quadTo(x(bend, -0.6f * middle), y(bend, -0.6f * middle), x(long, 0f), y(long, 0f))
        }
        path.close()
        paint.color = color
        canvas.withTranslation(x, y) { withRotation(135 * cross) { drawPath(path, paint) } }
    }

    companion object {
        private const val LONG = 6f

        /** As large as the star in Lucide's `sparkles`, which it comes out of: that reaches 9.2 of 24 from its middle. */
        const val IN_THE_STAR = Design.Size.icon * (9.2f / 24) / LONG
    }
}
