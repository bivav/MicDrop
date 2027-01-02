package com.bivav.micdrop.keyboard

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.graphics.Canvas
import android.graphics.Paint
import android.os.SystemClock
import android.view.MotionEvent
import android.view.View
import android.view.animation.DecelerateInterpolator
import android.view.animation.OvershootInterpolator
import android.widget.Button
import androidx.core.graphics.withTranslation
import androidx.core.graphics.withScale
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.mochi.WaveMotion
import kotlin.math.PI
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.sin

/**
 * Last above the keys. While it listens it is wide, with the wave beside Mochi, who sits in the mic's place ([MochiStage]), and a tap
 * finishes. Then Mochi drops from here, three dots move while it writes, and the mic comes back. Where Mochi can't be drawn, the mic
 * stays and is pink. On the big mic ([BigMicView]) it is ⌨, which brings the keys, also while Mochi listens there. When the keyboard
 * opens on the mic, Mochi itself is in it on the keys, in place of the mic, and listens there without the wide wave ([MicFirstStage]).
 */
@SuppressLint("ViewConstructor")
class MicButton(private val look: Look, private val controller: KeyboardController, feedback: Feedback, motion: WaveMotion) : View(look.context) {
    private val presses = Presses(
        this, press = feedback::button, release = {}, holdAfter = Design.Time.holdForRaw,
        hold = {
            if (!showsKeys) {
                feedback.button()
                controller.dictation.holdMic()
            }
        },
        tap = { if (showsKeys) controller.showKeys() else controller.dictation.tapMic(it) },
    )

    /** ⌨ in place of the mic: the big mic is there to talk. */
    private var showsKeys = false

    /** Mochi is in it, in place of the mic: no wide wave, and the dots in the middle. */
    private var holdsMochi = false
    private val wave = SilkWave(look, motion)
    private val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = look.color(Design.Color.silkDeep) }
    private var isListening = false
    private var isWaving = false
    private var isWide = false
    private var isWriting = false

    // Each from 0 to 1.
    private val growth = Moving { requestLayout() }
    private val waves = Moving { invalidate() }
    private val dots = Moving { invalidate() }
    private val sign = Moving(1f) { invalidate() }

    init {
        background = Glass(look)
        isClickable = true
    }

    /** One value on its way to another. At once when animations are off. */
    private inner class Moving(var now: Float = 0f, private val moved: () -> Unit) {
        private var animator: ValueAnimator? = null

        fun to(end: Float, time: Long, after: Long = 0, springs: Boolean = false) {
            animator?.cancel()
            if (!isAttachedToWindow || !Look.moves) {
                now = end
                return moved()
            }
            animator = ValueAnimator.ofFloat(now, end).apply {
                duration = time
                startDelay = after
                interpolator = if (springs) OvershootInterpolator(1.2f) else DecelerateInterpolator()
                addUpdateListener {
                    now = it.animatedValue as Float
                    moved()
                }
                start()
            }
        }
    }

    fun refresh() {
        val status = controller.state.status.value
        val mic = status.mic
        // On the big mic, that one listens and writes ([BigMicView]): this one stays small and still.
        val onBigMic = controller.state.screen.value == Screen.MIC
        val listens = mic is Mic.Recording
        val writes = mic == Mic.Processing
        holdsMochi = status.opensOnMic && !onBigMic
        val wide = status.isBusy && !onBigMic && !holdsMochi
        if (wide != isWide) {
            isWide = wide
            growth.to(if (isWide) 1f else 0f, 360, springs = isWide)
        }
        val waving = listens && !onBigMic && !holdsMochi
        if (waving != isWaving) {
            isWaving = waving
            if (waving) waves.to(1f, 250, after = 100) else waves.to(0f, 300, after = 100)
        }
        val dotted = writes && !onBigMic
        if (dotted != isWriting) {
            isWriting = dotted
            if (dotted) dots.to(1f, 200, after = 450) else dots.to(0f, 100)
        }
        isListening = listens
        showsKeys = onBigMic
        isEnabled = showsKeys || listens || mic == Mic.Idle && !status.isStarting || mic is Mic.Message
        contentDescription = if (showsKeys) Strings.Voice.showKeys else if (listens) Strings.Voice.finish else if (writes) Strings.Voice.writing else Strings.Voice.dictate
        setSpokenHint(if (showsKeys || writes) "" else if (listens) Strings.Voice.finishHint else Strings.Voice.dictateHint)
        invalidate()
    }

    /** Mochi has its place, or it is back. */
    fun showsSign(shows: Boolean) = if (shows) sign.to(1f, 320, springs = true) else sign.to(0f, 80)

    /** The wave moved on. */
    fun waveMoved() {
        if (waves.now > 0) invalidate()
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val wide = Design.Size.stripMic + (Design.Size.micListening - Design.Size.stripMic) * growth.now
        setMeasuredDimension(look.round(wide), MeasureSpec.getSize(heightMeasureSpec))
    }

    override fun onDraw(canvas: Canvas) {
        val middle = getHeight() / 2f
        val start = look.px(Design.Size.micWaveStart)
        // The room for the wave comes with the width
        if (waves.now > 0) canvas.withTranslation(start, middle - look.px(Design.Size.micWaveHeight) / 2) { wave.draw(this, waves.now * growth.now.coerceIn(0f, 1f)) }
        if (dots.now > 0) drawDots(canvas, if (holdsMochi) getWidth() - look.px(Design.Size.stripMic) / 2 else start + look.px(Design.Size.micWave) / 2, middle)
        if (sign.now <= 0) return
        val icon = look.icon(if (showsKeys) LineIcon.KEYBOARD else LineIcon.MIC, look.color(if (isListening) Design.Color.silkDeep else Design.Color.text))
        icon.alpha = (255 * sign.now.coerceIn(0f, 1f) * if (isEnabled) 1f else Design.Opacity.disabledMic).toInt()
        val x = getWidth() - look.px(Design.Size.stripMic) / 2
        val size = 0.3f + 0.7f * sign.now
        canvas.withTranslation(x, middle) {
            withScale(size, size) {
                withTranslation(-icon.intrinsicWidth / 2f, -icon.intrinsicHeight / 2f) { icon.draw(this) }
            }
        }
    }

    /** They take turns: the words are being written. */
    private fun drawDots(canvas: Canvas, x: Float, y: Float) {
        val time = SystemClock.uptimeMillis() % 1_050 / 1_050.0
        for (i in 0..2) {
            val up = if (Look.moves) max(0.0, sin(time * 2 * PI - i * 0.9)).pow(1.5).toFloat() else 0.5f
            dot.alpha = (255 * dots.now * (0.4f + 0.6f * up)).toInt()
            canvas.drawCircle(x + (i - 1) * look.px(10f), y - look.px(2.5f) * up, look.px(2.5f), dot)
        }
        if (Look.moves) postInvalidateOnAnimation()
    }

    override fun getAccessibilityClassName(): CharSequence = Button::class.java.name

    @SuppressLint("ClickableViewAccessibility") // Presses calls performClick
    override fun onTouchEvent(event: MotionEvent) = presses.onTouch(event)

    override fun performClick(): Boolean {
        super.performClick()
        presses.click()
        return true
    }

    override fun setPressed(pressed: Boolean) {
        if (pressed != isPressed) givesIn(pressed)
        super.setPressed(pressed)
    }
}
