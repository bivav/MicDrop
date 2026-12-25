package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.content.res.ColorStateList
import android.graphics.Canvas
import android.graphics.Paint
import android.text.TextUtils
import android.view.Gravity
import android.view.accessibility.AccessibilityEvent
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import com.bivav.micdrop.R
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings

private const val MATCH = LinearLayout.LayoutParams.MATCH_PARENT
private const val WRAP = LinearLayout.LayoutParams.WRAP_CONTENT

/** Above the keys: suggestions while typing, otherwise what the mic is doing. Then Fix or Undo, and the mic. */
@SuppressLint("ViewConstructor")
class StripView(private val look: Look, private val controller: KeyboardController, feedback: Feedback) : LinearLayout(look.context) {
    private val suggestions = SuggestionBar(look, controller.typing::pickSuggestion)
    private val styles = StyleChips(look, controller, feedback)
    private val cancel = PressButton(context, press = feedback::button, tap = { controller.dictation.closeVoice() }).apply {
        setImageDrawable(look.icon(R.drawable.ic_close, look.color(Design.Color.secondaryText)))
        contentDescription = Strings.Voice.cancel
        setPadding(look.round(13f), 0, look.round(13f), 0)
    }
    private val level = TextButton(context, controller::nextLevel).apply {
        setTextDp(Design.Size.stripText)
        typeface = Look.semibold
        setTextColor(look.color(Design.Color.accent))
        background = look.pill(look.color(Design.Color.accent, Design.Opacity.pill), margin = (Design.Size.strip - 26) / 2)
        setPadding(look.round(10f), 0, look.round(10f), 0)
    }
    private val message = TextView(context).apply {
        setTextDp(Design.Size.stripText)
        setTextColor(look.color(Design.Color.secondaryText))
        maxLines = 2
        ellipsize = TextUtils.TruncateAt.END
        gravity = Gravity.CENTER_VERTICAL
    }
    private val spinner = ProgressBar(context).apply { indeterminateTintList = ColorStateList.valueOf(look.color(Design.Color.accent)) }
    private val side = TextButton(context) { if (controller.state.status.value.fix is Fix.Undo) controller.undoFix() else controller.fix() }.apply {
        setTextDp(Design.Size.stripButtonText)
        typeface = Look.semibold
        minWidth = look.round(Design.Size.stripMic)
        setPadding(look.round(8f), 0, look.round(8f), 0)
    }
    private val mic = PressButton(
        context, press = feedback::button, holdAfter = Design.Time.holdForRaw, tap = controller.dictation::tapMic,
        hold = {
            feedback.button()
            controller.dictation.holdMic()
        },
    ).apply {
        background = look.pill(look.color(Design.Color.accent))
        contentDescription = Strings.Voice.dictate
        setSpokenHint(Strings.Voice.dictateHint)
    }

    init {
        orientation = HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setPadding(look.round(Design.Size.stripPadding), 0, look.round(Design.Size.stripPadding), 0)
        val gap = look.round(Design.Size.stripGap)
        val button = look.round(Design.Size.stripMic)
        addView(cancel, LayoutParams(look.round(Design.Size.touchTarget), MATCH))
        addView(level, LayoutParams(WRAP, MATCH).apply { marginEnd = look.round(8f) })
        addView(suggestions, LayoutParams(0, MATCH, 1f))
        addView(styles, LayoutParams(0, MATCH, 1f))
        addView(message, LayoutParams(0, MATCH, 1f))
        addView(spinner, LayoutParams(look.round(18f), look.round(18f)).apply { marginEnd = gap })
        addView(side, LayoutParams(WRAP, MATCH).apply { marginStart = gap })
        addView(mic, LayoutParams(button, button).apply { marginStart = gap })
        refresh()
    }

    fun refresh() {
        val status = controller.state.status.value
        val suggests = controller.state.showsSuggestions
        val mic = status.mic
        val isIdle = mic == Mic.Idle && !status.isBusy
        val fix = status.fix.takeIf { isIdle && status.restyle == null }
        suggestions.isShown(suggests)
        styles.isShown(isIdle && !suggests && status.restyle != null)
        status.restyle?.let(styles::show)
        cancel.isShown(status.isBusy)
        level.isShown(isIdle && !suggests && status.restyle == null)
        level.text = Strings.Level.pill(status.levelTitle)
        level.contentDescription = Strings.Level.spoken(status.levelTitle)
        level.setSpokenHint(if (status.hasCustomPrompt) Strings.Level.customHint else Strings.Level.switchHint)

        message.isShown(!suggests && !(isIdle && status.restyle != null))
        message.text = when {
            mic is Mic.NeedsSetup -> mic.message
            mic is Mic.Message -> mic.text
            status.isBusy -> Strings.Strip.processing
            fix == Fix.Fixing -> Strings.Strip.fixing
            fix != null -> ""
            else -> Strings.Strip.hint
        }
        message.gravity = Gravity.CENTER_VERTICAL or if (fix == Fix.Fixing) Gravity.END else Gravity.START
        spinner.isShown(fix == Fix.Fixing)

        // Always in the same place, dimmer while there is nothing to fix.
        side.isShown(fix != Fix.Fixing && !status.isBusy && (mic !is Mic.NeedsSetup || suggests))
        val undoes = fix is Fix.Undo
        val isOn = undoes || status.canFix && mic == Mic.Idle && status.restyle?.pending == null
        side.text = if (undoes) Strings.Strip.undo else Strings.Strip.fix
        side.contentDescription = if (undoes) Strings.Strip.undo else Strings.Strip.fixSpoken
        side.setSpokenHint(if (undoes) Strings.Strip.undoHint else Strings.Strip.fixHint)
        side.isEnabled = isOn
        side.alpha = if (isOn) 1f else 0.5f // the iPhone dims a button that is off, too
        side.setTextColor(if (isOn) look.color(Design.Color.accent) else look.color(Design.Color.secondaryText, Design.Opacity.sideButtonOffText))
        side.background = look.pill(look.color(Design.Color.accent, if (isOn) Design.Opacity.sideButton else Design.Opacity.sideButtonOff),
            margin = (Design.Size.strip - Design.Size.stripMic) / 2)

        this.mic.isEnabled = mic == Mic.Idle && !status.isStarting || mic is Mic.Message
        this.mic.alpha = if (this.mic.isEnabled) 1f else Design.Opacity.disabledMic
        this.mic.setImageDrawable(look.icon(if (mic == Mic.Processing) R.drawable.ic_sparkle else R.drawable.ic_mic, look.color(Design.Color.onAccent)))
        val margin = look.round((Design.Size.stripMic - Design.Size.stripMicSymbol - 4) / 2)
        this.mic.setPadding(margin, margin, margin, margin)
    }

    fun showSuggestions(words: List<String>) = suggestions.show(words)
}

/** Three words: the best in the middle, the next on its left. */
@SuppressLint("ViewConstructor")
class SuggestionBar(private val look: Look, private val pick: (String) -> Unit) : LinearLayout(look.context) {
    private val words = List(3) { place ->
        TextButton(context) { shown.getOrNull(RANKS[place])?.let(pick) }.apply {
            val isBest = RANKS[place] == 0
            typeface = if (isBest) Look.semibold else android.graphics.Typeface.SANS_SERIF
            setTextColor(look.color(Design.Color.text, if (isBest) 1f else Design.Opacity.otherSuggestion))
            setTextDp(Design.Size.suggestionText)
            ellipsize = TextUtils.TruncateAt.MIDDLE
            setPadding(look.round(4f), 0, look.round(4f), 0)
            setSpokenHint(Strings.Strip.suggestionHint)
        }
    }
    private var shown: List<String> = emptyList()
    private val line = Paint().apply { color = look.color(Design.Color.secondaryText, Design.Opacity.divider) }

    init {
        setWillNotDraw(false)
        for (word in words) addView(word, LayoutParams(0, MATCH, 1f))
    }

    /** Best first. */
    fun show(best: List<String>) {
        shown = best
        for ((place, view) in words.withIndex()) {
            val word = best.getOrNull(RANKS[place])
            view.text = word.orEmpty()
            view.isEnabled = word != null
            view.importantForAccessibility = if (word == null) IMPORTANT_FOR_ACCESSIBILITY_NO else IMPORTANT_FOR_ACCESSIBILITY_YES
            // A long word gets smaller rather than cut.
            val room = view.width - view.paddingStart - view.paddingEnd
            view.setTextDp(Design.Size.suggestionText)
            if (word != null && room > 0) {
                val needed = view.paint.measureText(word)
                if (needed > room) view.setTextDp(Design.Size.suggestionText * maxOf(0.65f, room / needed * 0.98f))
            }
        }
        // Android 10 puts the three changes together and leaves out that the words changed. TalkBack then read old ones.
        notifySubtreeAccessibilityStateChanged(this, this, AccessibilityEvent.CONTENT_CHANGE_TYPE_SUBTREE)
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        val half = look.px(10f)
        for (i in 1..2) if (shown.size > i) {
            val x = width * i / 3f
            canvas.drawRect(x - look.px(0.5f), height / 2f - half, x + look.px(0.5f), height / 2f + half, line)
        }
    }

    private companion object {
        val RANKS = listOf(1, 0, 2)
    }
}

/** Raw · Light · Balanced · Polished: puts the last dictation there in another style. Also on the voice screen. */
@SuppressLint("ViewConstructor")
class StyleChips(private val look: Look, controller: KeyboardController, feedback: Feedback) : LinearLayout(look.context) {
    private class Chip(val style: Style, val label: TextButton, val spinner: ProgressBar)

    private val chips = Style.entries.map { style ->
        Chip(
            style,
            TextButton(context) {
                feedback.button()
                controller.dictation.restyle(style)
            }.apply {
                setTextDp(Design.Size.chipText)
                typeface = Look.semibold
                text = style.title
            },
            ProgressBar(context).apply { indeterminateTintList = ColorStateList.valueOf(look.color(Design.Color.accent)) },
        )
    }

    init {
        gravity = Gravity.CENTER_VERTICAL
        for ((i, chip) in chips.withIndex()) {
            val slot = FrameLayout(context)
            slot.addView(chip.label, FrameLayout.LayoutParams(MATCH, MATCH))
            slot.addView(chip.spinner, FrameLayout.LayoutParams(look.round(16f), look.round(16f), Gravity.CENTER))
            addView(slot, LayoutParams(0, MATCH, 1f).apply { if (i > 0) marginStart = look.round(Design.Size.chipGap) })
        }
    }

    fun show(offer: Restyle) {
        for (chip in chips) {
            val isSelected = offer.selected == chip.style
            val isPending = offer.pending == chip.style
            chip.label.isSelected = isSelected
            chip.label.isEnabled = offer.pending == null
            chip.label.setTextColor(
                if (isPending) 0 else look.color(if (isSelected) Design.Color.onAccent else Design.Color.accent),
            )
            chip.label.background = look.pill(look.color(Design.Color.accent, if (isSelected) 1f else Design.Opacity.pill),
                margin = (Design.Size.touchTarget - Design.Size.chipHeight) / 2)
            chip.label.alpha = if (offer.pending != null && !isPending) 0.4f else 1f
            chip.label.setSpokenHint(if (isSelected) Strings.Level.currentHint else Strings.Level.restyleHint)
            chip.spinner.isShown(isPending)
        }
    }
}

