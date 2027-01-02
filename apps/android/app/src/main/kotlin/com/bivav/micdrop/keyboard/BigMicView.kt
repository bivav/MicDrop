package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.Shader
import android.os.SystemClock
import android.view.MotionEvent
import android.view.View
import android.widget.Button
import androidx.core.graphics.ColorUtils
import androidx.core.graphics.withScale
import androidx.core.graphics.withTranslation
import com.bivav.micdrop.core.Rect
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.mochi.MochiView
import com.bivav.micdrop.mochi.WaveMotion
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.pow

/**
 * The key area the keyboard can open on, with Mochi sitting in it ([MicFirstStage] draws Mochi; this draws its floor). All of it
 * can be tapped to talk, or held for Raw, as the mic in the strip, which is ⌨ meanwhile. The floor has Mochi's soft shadow and
 * the spotlight, which grows a little with the voice. Where Mochi lands, its glow swells and a ring of pink light runs over the
 * places of the keys. "Tap to talk" is small below, with three dots in front of "Writing…". See `dictation.md`, Opens on the mic.
 */
@SuppressLint("ViewConstructor")
class BigMicView(
    private val look: Look,
    private val controller: KeyboardController,
    private val feedback: Feedback,
    private val motion: WaveMotion,
    /** Where Mochi is: its shadow, how it listens and where it lands. */
    private val floor: MicFirstStage.Floor,
    /** Where the keys will be, from the top left of this view, which is theirs. */
    private val keyFrames: () -> List<Rect>,
) : View(look.context) {
    private val presses = Presses(
        this, press = feedback::button, release = {}, holdAfter = Design.Time.holdForRaw,
        hold = {
            feedback.button()
            controller.dictation.holdMic()
        },
        tap = controller.dictation::tapMic,
    )
    private val words = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = look.color(Design.Color.secondaryText)
        textSize = look.px(Design.Size.bigMicText)
        typeface = Look.medium
    }
    private val soft = Paint(Paint.ANTI_ALIAS_FLAG)
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = look.color(Design.Color.silkDeep) }

    /** Where Mochi can't be drawn, the mic is in its place. */
    private val pinkMic = look.icon(LineIcon.MIC, look.color(Design.Color.silkDeep), Design.Size.mochiArea * 1.4f)
    private val corner = look.px(Design.Size.keyCorner)

    private var listens = false
    private var writes = false

    init {
        isClickable = true
        refresh()
    }

    /** The status changed. */
    fun refresh() {
        val status = controller.state.status.value
        listens = status.mic is Mic.Recording
        writes = status.mic == Mic.Processing
        isEnabled = !status.isStarting && !writes
        contentDescription = if (listens) Strings.Voice.finish else if (writes) Strings.Voice.writing else Strings.Voice.tapToTalk
        setSpokenHint(if (listens) Strings.Voice.finishHint else if (writes) "" else Strings.Voice.dictateHint)
        invalidate()
    }

    private fun dp(dp: Double) = look.px(dp.toFloat())

    override fun onDraw(canvas: Canvas) {
        val unit = look.px(Design.Size.mochiArea)
        val floorY = height * Design.Size.mochiFloorAt
        val x = dp(floor.x)
        val level = motion.level(0.0).toFloat()
        val live = floor.listens.toFloat()

        // The spotlight where it falls on the floor: brighter and wider while it listens, with the voice. Gone with Mochi
        // while it writes.
        val there = if (writes && floor.drop == null) 0f else 1f
        val beam = unit * Design.Size.mochiBeam * (1 + 0.35f * live * level)
        pool(canvas, x, floorY, beam, beam * 0.2f, look.color(Design.Color.beam), (0.55f + 0.45f * live) * there)
        pool(canvas, x, floorY, beam * 0.8f, beam * 0.16f, look.color(Design.Color.silkSoft), (0.10f + 0.35f * level) * live * there)

        // Its shadow, always right under it: small and darker where it touches the floor, wider and fainter the higher it is,
        // long when it lies down.
        if (floor.seen > 0.01) {
            val away = 1 + floor.high.toFloat() / 45
            val lying = floor.lying.toFloat()
            val wide = unit * (1.05f + 1.2f * lying) * (1 + floor.high.toFloat() / 160)
            val shade = look.color(Design.Color.mochiShade)
            pool(canvas, x, floorY + look.px(1f), wide, unit * (0.2f + 0.05f * lying), shade, floor.seen.toFloat() / away)
            pool(canvas, x, floorY + look.px(1f), wide * 0.5f, unit * 0.1f, shade, floor.seen.toFloat() * 0.7f / (away * away))
        }

        // Where it lands: its glow swells with each bounce, as when it listens, and the places of the keys light up.
        floor.drop?.let { drop ->
            val since = MochiView.now() - floor.droppedAt
            val glows = Design.Time.mochiGlow / 1000.0
            for (hit in drop.hits) {
                val t = since - hit.time
                if (t < 0 || t > glows) continue
                val k = t / glows
                val radius = unit * (1.4f + Design.Size.mochiGlow * (1 - (1 - k).pow(2.4)).toFloat())
                glow(canvas, dp(hit.x), dp(hit.y) - top, radius, (hit.power * min(1.0, t / 0.08) * (1 - k).pow(1.4)).toFloat())
            }
            val px = look.px(1f)
            for (at in keyFrames()) {
                val (down, lit) = drop.givesWay((at.centerX / px).toDouble(), ((at.centerY + top) / px).toDouble(), since)
                if (lit < 0.004) continue
                fill.color = look.color(Design.Color.voice, lit.toFloat())
                canvas.drawRoundRect(at.left, at.top + dp(down), at.right, at.bottom + dp(down), corner, corner, fill)
            }
        }

        if (!floor.isDrawn) {
            val y = height * Design.Size.mochiAreaAt
            canvas.withTranslation(width / 2f - pinkMic.intrinsicWidth / 2f, y - pinkMic.intrinsicHeight / 2f) { pinkMic.draw(this) }
        }
        drawWords(canvas)
        if (Look.moves && (writes || floor.drop != null)) postInvalidateOnAnimation()
    }

    /** "Tap to talk", small at the bottom; while it writes, three dots that take turns in front of the words. */
    private fun drawWords(canvas: Canvas) {
        val text = if (listens) Strings.Voice.tapToFinish else if (writes) Strings.Voice.writing else Strings.Voice.tapToTalk
        val size = look.px(Design.Size.bigMicDot)
        val gap = look.px(8f) // not in shared/design: as the playground has it
        val dots = if (writes) size * 6 + size * 2.6f + gap else 0f
        val left = (width - dots - words.measureText(text)) / 2
        val baseline = height - look.px(28f) - words.descent() // not in shared/design: as the playground has it
        val middle = baseline + (words.ascent() + words.descent()) / 2
        if (writes) {
            val time = SystemClock.uptimeMillis() / 1000.0
            for (i in 0..2) {
                val p = ((time - i * 0.15) % 1.05 + 1.05) % 1.05 / 1.05
                val up = if (!Look.moves) 0.5 else if (p < 0.25) p / 0.25 else if (p < 0.55) 1 - (p - 0.25) / 0.3 else 0.0
                dot.alpha = (255 * (0.4 + 0.6 * up)).toInt()
                canvas.drawCircle(left + size + i * size * 3.3f, middle - size * 1.5f * up.toFloat(), size, dot)
            }
        }
        canvas.drawText(text, left + dots, baseline, words)
    }

    /** A soft oval of [color] that fades out to its edge, lying on the floor. */
    private fun pool(canvas: Canvas, x: Float, y: Float, rx: Float, ry: Float, color: Int, alpha: Float) {
        if (alpha <= 0.005f || rx <= 0f) return
        soft.shader = RadialGradient(0f, 0f, rx, color, ColorUtils.setAlphaComponent(color, 0), Shader.TileMode.CLAMP)
        soft.alpha = (255 * alpha.coerceAtMost(1f)).toInt()
        canvas.withTranslation(x, y) { withScale(1f, ry / rx) { drawCircle(0f, 0f, rx, soft) } }
    }

    /** Mochi's glow, as its own drawing makes it: brightest at its body, falling off softly, with no edge. */
    private fun glow(canvas: Canvas, x: Float, y: Float, radius: Float, alpha: Float) {
        if (alpha <= 0.005f) return
        val color = look.color(Design.Color.mochiGlow)
        val stops = FloatArray(9) { it / 8f }
        val colors = IntArray(9) {
            val strength = (exp(-3.2 * it / 8) - exp(-3.2)) / (1 - exp(-3.2))
            ColorUtils.setAlphaComponent(color, (Color.alpha(color) * strength).toInt())
        }
        soft.shader = RadialGradient(0f, 0f, radius, colors, stops, Shader.TileMode.CLAMP)
        soft.alpha = (255 * alpha.coerceAtMost(1f)).toInt()
        canvas.withTranslation(x, y) { withScale(1f, 0.8f) { drawCircle(0f, 0f, radius, soft) } }
    }

    override fun setPressed(pressed: Boolean) {
        super.setPressed(pressed)
        invalidate()
    }

    override fun getAccessibilityClassName(): CharSequence = Button::class.java.name

    @SuppressLint("ClickableViewAccessibility") // Presses calls performClick
    override fun onTouchEvent(event: MotionEvent) = presses.onTouch(event)

    override fun performClick(): Boolean {
        super.performClick()
        presses.click()
        return true
    }
}
