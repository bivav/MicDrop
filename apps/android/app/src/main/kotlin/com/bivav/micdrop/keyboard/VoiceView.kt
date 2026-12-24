package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.Space
import android.widget.TextView
import com.bivav.micdrop.R
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings

private const val MATCH = LinearLayout.LayoutParams.MATCH_PARENT
private const val WRAP = LinearLayout.LayoutParams.WRAP_CONTENT

/**
 * Stands in for the keys while dictating and afterwards.
 *
 * ```
 *   (✕)            ✦ Light            (✓)     ✕ drops it · the pill changes the style · ✓ writes it
 *
 *    ～～～～～～ 2 · 1, then the waves ～～～～～～
 *                     0:07
 * ```
 * Once it is written, ✕ becomes ⌨ and ✓ the mic, and the styles and space · return · ⌫ appear below. The waves are a
 * mic too: tap to dictate or finish, hold for raw.
 */
@SuppressLint("ViewConstructor")
class VoiceView(private val look: Look, private val controller: KeyboardController, private val feedback: Feedback) : LinearLayout(look.context) {
    var takesTouches = true

    override fun dispatchTouchEvent(event: MotionEvent) = (takesTouches || event.actionMasked != MotionEvent.ACTION_DOWN) && super.dispatchTouchEvent(event)

    private val dictation get() = controller.dictation
    private val close = PressButton(context, press = feedback::button, tap = dictation::closeVoice).apply {
        background = look.pill(look.color(Design.Color.key))
        round(17f)
    }
    private val main = PressButton(context, press = feedback::button, tap = dictation::tapMic).apply {
        background = look.pill(look.color(Design.Color.accent))
        round(Design.Size.voiceButtonSymbol)
    }
    private val level = TextButton(context, controller::nextLevel).apply {
        setTextDp(Design.Size.voicePillText)
        typeface = Look.medium
        setTextColor(look.color(Design.Color.text))
        background = look.pill(look.color(Design.Color.key, Design.Opacity.voicePill), margin = (Design.Size.voiceTopBar - Design.Size.voicePill) / 2)
        setPadding(look.round(18f), 0, look.round(18f), 0)
    }
    private val wave = WaveView(look)
    private val count = TextView(context).apply {
        setTextDp(Design.Size.voiceCount)
        typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, 200, false)
        setTextColor(look.color(Design.Color.text))
        gravity = Gravity.CENTER
        includeFontPadding = false
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }
    private val message = TextView(context).apply {
        setTextDp(Design.Size.voiceStatusText)
        typeface = Look.medium
        fontFeatureSettings = "tnum" // the seconds don't jump about
        setTextColor(look.color(Design.Color.secondaryText))
        gravity = Gravity.CENTER
        setPadding(look.round(14f), 0, look.round(14f), 0)
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }
    private val area = Area()
    private val styles = StyleChips(look, controller, feedback)
    private val returnKey = key { controller.returnKey() }
    private val below = LinearLayout(context).apply { orientation = VERTICAL }

    init {
        orientation = VERTICAL
        val button = look.round(Design.Size.voiceButton)
        val side = look.round(Design.Size.voiceSidePadding)
        val top = LinearLayout(context).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(side, 0, side, 0)
            addView(close, LayoutParams(button, button))
            addView(Space(context), LayoutParams(0, 1, 1f))
            addView(level, LayoutParams(WRAP, MATCH))
            addView(Space(context), LayoutParams(0, 1, 1f))
            addView(main, LayoutParams(button, button))
        }
        addView(top, LayoutParams(MATCH, look.round(Design.Size.voiceTopBar)).apply { topMargin = look.round(Design.Size.voiceTopPadding) })
        addView(area, LayoutParams(MATCH, 0, 1f))

        val gap = look.round(8f)
        val height = look.round(Design.Size.voiceKey)
        val delete = PressButton(
            context,
            press = {
                feedback.key()
                controller.typing.startDeleting()
            },
            release = controller.typing::stopDeleting,
        ).apply {
            setImageDrawable(look.icon(R.drawable.ic_delete, look.color(Design.Color.text)))
            background = look.pill(look.color(Design.Color.key))
            contentDescription = Strings.Key.delete
            setPadding(look.round(11f), 0, look.round(11f), 0)
        }
        val space = key { controller.typing.space() }.apply { text = Strings.Key.space }
        val keys = LinearLayout(context).apply {
            gravity = Gravity.CENTER_VERTICAL
            addView(space, LayoutParams(0, height, 1f))
            addView(returnKey, LayoutParams(look.round(Design.Size.voiceReturnWidth), height).apply { marginStart = gap })
            addView(delete, LayoutParams(height, height).apply { marginStart = gap })
        }
        below.setPadding(look.round(10f), 0, look.round(10f), look.round(4f))
        below.addView(styles, LayoutParams(MATCH, look.round(Design.Size.touchTarget)))
        below.addView(keys, LayoutParams(MATCH, look.round(56f)))
        addView(below, LayoutParams(MATCH, WRAP))
        refresh()
    }

    private fun PressButton.round(symbol: Float) {
        val margin = look.round((Design.Size.voiceButton - symbol - 5) / 2) // the drawing has a margin of its own
        setPadding(margin, margin, margin, margin)
    }

    private fun key(tap: () -> Unit) = TextButton(context) {
        feedback.key()
        tap()
    }.apply {
        setTextDp(Design.Size.voiceKeyText)
        typeface = Look.medium
        setTextColor(look.color(Design.Color.text))
        background = look.pill(look.color(Design.Color.key))
    }

    fun refresh() {
        val status = controller.state.status.value
        val mic = status.mic
        val isBusy = status.isBusy
        val isWriting = mic == Mic.Processing
        val isListening = mic is Mic.Recording
        val ink = look.color(Design.Color.text)
        close.setImageDrawable(look.icon(if (isBusy) R.drawable.ic_close else R.drawable.ic_keyboard, ink))
        close.contentDescription = if (isBusy) Strings.Voice.cancel else Strings.Voice.showKeyboard

        main.setImageDrawable(
            look.icon(if (isWriting) R.drawable.ic_sparkle else if (isBusy) R.drawable.ic_check else R.drawable.ic_mic, look.color(Design.Color.onAccent)),
        )
        main.contentDescription = if (isBusy) Strings.Voice.finish else Strings.Voice.dictate
        main.setSpokenHint(if (isBusy) Strings.Voice.finishHint else Strings.Voice.startHint)
        val isMicOn = mic !is Mic.NeedsSetup && !isWriting
        main.isEnabled = isMicOn && status.countdown == null
        main.alpha = if (main.isEnabled) 1f else if (isWriting) 0.85f else 0.35f
        area.isEnabled = isMicOn

        level.text = Strings.Level.pill(status.levelTitle)
        level.contentDescription = Strings.Level.spoken(status.levelTitle)
        level.setSpokenHint(if (status.hasCustomPrompt) Strings.Level.customHint else Strings.Level.switchHint)
        level.isEnabled = !isWriting && (mic as? Mic.Recording)?.isRaw != true
        level.alpha = if (isWriting) 0.5f else 1f

        count.isShown(status.countdown != null)
        val digit = status.countdown?.toString().orEmpty()
        if (digit.isNotEmpty() && digit != count.text.toString() && Look.moves && isAttachedToWindow) {
            count.scaleX = 1.35f
            count.scaleY = 1.35f
            count.alpha = 0f
            count.animate().scaleX(1f).scaleY(1f).alpha(1f).setDuration(220).start()
        }
        count.text = digit
        wave.visibility = if (status.countdown == null) View.VISIBLE else View.INVISIBLE
        wave.phase = if (isWriting) WaveView.Phase.WRITING else if (isListening) WaveView.Phase.LISTENING else WaveView.Phase.RESTING
        message.text = when (mic) {
            is Mic.Recording -> clock(mic.seconds).let { if (mic.isRaw) Strings.Voice.rawTime(it) else it }
            Mic.Processing -> Strings.Voice.writing
            is Mic.NeedsSetup -> mic.message
            is Mic.Message -> mic.text
            Mic.Idle -> if (isBusy) "" else if (status.restyle == null) Strings.Voice.hint else Strings.Voice.done
        }
        area.contentDescription = if (isListening) Strings.Voice.stop else Strings.Voice.dictate
        area.stateDescription(message.text)
        area.setSpokenHint(if (isListening) Strings.Voice.stopHint else Strings.Voice.dictateHint)

        below.isShown(!isBusy)
        styles.visibility = if (mic == Mic.Idle && status.restyle != null) View.VISIBLE else View.INVISIBLE
        status.restyle?.let(styles::show)
        returnKey.text = controller.state.keys.value.returnLabel
    }

    fun showLevels(levels: List<Float>) {
        wave.voice = WaveView.strength(levels)
    }

    /** For pictures. */
    fun holdWave(seconds: Double) {
        wave.heldAt = seconds
    }

    private fun clock(seconds: Int) = "${seconds / 60}:${(seconds % 60).toString().padStart(2, '0')}"

    /** The count, then the waves, with the time or a message below. */
    private inner class Area : FrameLayout(look.context) {
        private val presses = Presses(
            this, press = feedback::button, release = {}, holdAfter = Design.Time.holdForRaw,
            hold = {
                feedback.button()
                dictation.holdMic()
            },
            tap = dictation::tapMic,
        )

        init {
            isClickable = true
            val inside = LinearLayout(context).apply { orientation = VERTICAL }
            val stage = FrameLayout(context).apply {
                addView(wave, LayoutParams(MATCH, MATCH, Gravity.CENTER))
                addView(count, LayoutParams(MATCH, MATCH))
            }
            inside.addView(stage, LayoutParams(MATCH, 0, 1f))
            inside.addView(message, LayoutParams(MATCH, WRAP).apply { topMargin = look.round(2f) })
            addView(inside, FrameLayout.LayoutParams(MATCH, MATCH))
        }

        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            setPadding(0, 0, 0, look.round(if (controller.state.status.value.isBusy) 22f else 2f))
            super.onMeasure(widthMeasureSpec, heightMeasureSpec)
        }

        fun stateDescription(text: CharSequence) {
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.R) stateDescription = text
        }

        override fun getAccessibilityClassName(): CharSequence = Button::class.java.name

        override fun onInterceptTouchEvent(event: MotionEvent) = true

        @SuppressLint("ClickableViewAccessibility") // Presses calls performClick
        override fun onTouchEvent(event: MotionEvent) = presses.onTouch(event)

        override fun performClick(): Boolean {
            super.performClick()
            presses.click()
            return true
        }
    }
}
