package com.bivav.micdrop.keyboard

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Shader
import android.text.TextUtils
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityEvent
import android.view.animation.DecelerateInterpolator
import android.view.animation.LinearInterpolator
import android.view.animation.OvershootInterpolator
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.view.ViewCompat
import com.bivav.micdrop.R
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import kotlin.math.abs

private const val MATCH = LinearLayout.LayoutParams.MATCH_PARENT
private const val WRAP = LinearLayout.LayoutParams.WRAP_CONTENT

/**
 * Above the keys: the pill, or suggestions while typing, or the row for what was said or typed. Then the star that opens the
 * row, the three dots and the mic. Over the clipboard panel: the way back, its name, the bin ([askToClear]) and the mic.
 */
@SuppressLint("ViewConstructor")
class StripView(
    private val look: Look, private val controller: KeyboardController, feedback: Feedback, askToClear: () -> Unit,
) : LinearLayout(look.context) {
    private val suggestions = SuggestionBar(look, controller.typing::pickSuggestion)
    private val styles = StyleRowView(look, controller, feedback)
    private val cancel = PressButton(context, press = feedback::button, tap = { controller.dictation.closeVoice() }).apply {
        setImageDrawable(look.icon(R.drawable.ic_close, look.color(Design.Color.secondaryText)))
        contentDescription = Strings.Voice.cancel
        setPadding(look.round(13f), 0, look.round(13f), 0)
    }
    private val back = PressButton(context, press = feedback::button, tap = { controller.clips.hide() }).apply {
        setImageDrawable(look.icon(R.drawable.ic_back, look.color(Design.Color.text)))
        contentDescription = Strings.Clipboard.close
        setPadding(look.round(11f), 0, look.round(11f), 0)
    }
    private val title = look.stripTitle(Strings.Clipboard.title)
    private val pill = TextButton(context, controller::nextStyle).apply {
        setTextDp(Design.Size.stripText)
        typeface = Look.semibold
        setTextColor(look.color(Design.Color.accent))
        background = look.pill(look.color(Design.Color.accent, Design.Opacity.pill), margin = (Design.Size.strip - 26) / 2)
        setPadding(look.round(10f), 0, look.round(10f), 0)
        setSpokenHint(Strings.Level.switchHint)
    }
    private val message = TextView(context).apply {
        setTextDp(Design.Size.stripText)
        setTextColor(look.color(Design.Color.secondaryText))
        maxLines = 2
        ellipsize = TextUtils.TruncateAt.END
        gravity = Gravity.CENTER_VERTICAL or Gravity.START
    }
    private val bin = circle(R.drawable.ic_bin, Strings.Clipboard.clear, feedback, askToClear)
    private val star = circle(R.drawable.ic_polish, Strings.Strip.rewrite, feedback = null, controller::openStyles).apply {
        setSpokenHint(Strings.Strip.rewriteHint)
    }

    /** Where the menu opens. */
    val dots = DotsButton(look, controller::openMenu)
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
        val gap = look.round(Design.Size.stripButtonGap)
        val button = look.round(Design.Size.stripMic)
        addView(cancel, LayoutParams(look.round(Design.Size.touchTarget), MATCH))
        addView(back, LayoutParams(look.round(Design.Size.touchTarget), MATCH))
        addView(title, LayoutParams(0, MATCH, 1f))
        addView(pill, LayoutParams(WRAP, MATCH).apply { marginEnd = gap })
        addView(suggestions, LayoutParams(0, MATCH, 1f))
        addView(styles, LayoutParams(0, MATCH, 1f))
        addView(message, LayoutParams(0, MATCH, 1f))
        for (view in listOf(bin, star, dots)) addView(view, LayoutParams(button, MATCH).apply { marginStart = gap })
        addView(mic, LayoutParams(button, button).apply { marginStart = gap })
        refresh()
    }

    private fun circle(icon: Int, name: String, feedback: Feedback?, tap: () -> Unit) =
        PressButton(context, press = { feedback?.button() }, tap = { tap() }).apply {
            val side = (Design.Size.stripMic - Design.Size.stripMicSymbol - 5) / 2 // the drawing has a margin of its own
            val above = (Design.Size.strip - Design.Size.stripMic) / 2
            setPadding(look.round(side), look.round(side + above), look.round(side), look.round(side + above))
            setImageDrawable(look.icon(icon, look.color(Design.Color.accent)))
            background = look.sideCircle()
            contentDescription = name
        }

    private fun View.isOn(isOn: Boolean) {
        isEnabled = isOn
        alpha = if (isOn) 1f else Design.Opacity.disabledMic
    }

    fun refresh() {
        val status = controller.state.status.value
        val hasPanel = controller.state.screen.value == Screen.CLIPBOARD
        val suggests = controller.state.showsSuggestions && !hasPanel
        val mic = status.mic
        val isIdle = mic == Mic.Idle && !status.isBusy
        val row = status.row.takeIf { isIdle && !hasPanel }
        suggestions.isShown(suggests)
        styles.isShown(row != null)
        styles.show(row)
        cancel.isShown(status.isBusy)
        back.isShown(hasPanel && !status.isBusy)
        pill.isShown(isIdle && !suggests && !hasPanel && row == null)
        pill.text = Strings.Level.pill(status.shownStyle.title)
        pill.contentDescription = Strings.Level.spoken(status.shownStyle.title)

        val words = when {
            mic is Mic.NeedsSetup -> mic.message
            mic is Mic.Message -> mic.text
            status.isBusy -> Strings.Strip.processing
            else -> "" // room between the two sides
        }
        message.text = words
        message.isShown(!suggests && row == null && !(hasPanel && words.isEmpty()))
        title.isShown(hasPanel && words.isEmpty())

        bin.isShown(hasPanel)
        bin.isOn(controller.state.copied.value.list?.recent?.isNotEmpty() == true)

        // Also while a message shows, so that nothing moves.
        val hasRoom = !hasPanel && !status.isBusy
        star.isShown(hasRoom && row == null && (mic !is Mic.NeedsSetup || suggests))
        star.isOn(isIdle && status.canRewrite && !status.isFixing || suggests && status.canRewrite)
        dots.isShown(hasRoom && !status.isPassword && (controller.state.offersMenu || mic is Mic.Message) && (row == null || fits(styles)))
        dots.show(isOn = controller.state.offersMenu && !status.isWriting, isFixing = status.isFixing)

        this.mic.isEnabled = mic == Mic.Idle && !status.isStarting || mic is Mic.Message
        this.mic.alpha = if (this.mic.isEnabled) 1f else Design.Opacity.disabledMic
        this.mic.setImageDrawable(look.icon(if (mic == Mic.Processing) R.drawable.ic_sparkle else R.drawable.ic_mic, look.color(Design.Color.onAccent)))
        val margin = look.round((Design.Size.stripMic - Design.Size.stripMicSymbol - 4) / 2)
        this.mic.setPadding(margin, margin, margin, margin)
    }

    /** On a small phone there is no room for the dots beside the row. */
    private fun fits(row: StyleRowView): Boolean {
        val width = if (width > 0) width else resources.displayMetrics.widthPixels
        val buttons = 2 * (Design.Size.stripMic + Design.Size.stripButtonGap)
        return row.neededWidth() <= width - paddingStart - paddingEnd - look.round(buttons)
    }

    fun showSuggestions(words: List<String>) = suggestions.show(words)
}

/** The round background of a button beside the mic. */
private fun Look.sideCircle() =
    pill(color(Design.Color.accent, Design.Opacity.sideButton), margin = (Design.Size.strip - Design.Size.stripMic) / 2)

/** The three dots. Light runs along them while Fix, which is behind them, corrects. */
@SuppressLint("ViewConstructor")
class DotsButton(private val look: Look, private val tap: () -> Unit) : View(look.context) {
    private val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = look.color(Design.Color.accent) }
    private val light = RunningLight { invalidate() }
    private var isFixing = false

    init {
        background = look.sideCircle()
        contentDescription = Strings.Strip.more
        setOnClickListener { tap() }
    }

    fun show(isOn: Boolean, isFixing: Boolean) {
        isEnabled = isOn
        alpha = if (isOn || isFixing) 1f else Design.Opacity.disabledMic
        this.isFixing = isFixing
        contentDescription = if (isFixing) Strings.Strip.fixing else Strings.Strip.more
        light.isOn = isFixing
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        for (i in 0..2) {
            dot.alpha = if (isFixing) (255 * light.at((i + 0.5f) / 3)).toInt() else 255
            canvas.drawCircle(width / 2f + (i - 1) * look.px(7f), height / 2f, look.px(2.25f), dot)
        }
    }

    override fun getAccessibilityClassName(): CharSequence = android.widget.Button::class.java.name

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        light.isOn = false
    }
}

/** A light that runs from left to right, again and again: something is being written. Still when animations are off. */
class RunningLight(private val moved: () -> Unit) {
    private var place = 0f
    private var animator: ValueAnimator? = null

    var isOn = false
        set(value) {
            if (value == field) return
            field = value
            animator?.cancel()
            animator = if (!value || !Look.moves) null else ValueAnimator.ofFloat(-0.6f, 1.6f).apply {
                duration = 1100
                interpolator = LinearInterpolator()
                repeatCount = ValueAnimator.INFINITE
                addUpdateListener {
                    place = it.animatedValue as Float
                    moved()
                }
                start()
            }
            moved()
        }

    /** How bright it is there, 0 being the left end and 1 the right. */
    fun at(x: Float): Float = if (animator == null) 0.6f else 0.35f + 0.65f * maxOf(0f, 1 - abs(x - place) / 0.4f)
}

/**
 * Three words: the best in the middle, the next on its left. They share their room by the length of the words, all in one
 * size. When not all of them can be read, the best stay.
 */
@SuppressLint("ViewConstructor")
class SuggestionBar(private val look: Look, private val pick: (String) -> Unit) : LinearLayout(look.context) {
    private val words = List(3) { place ->
        TextButton(context) { shown.getOrNull(RANKS[place])?.let(pick) }.apply {
            val isBest = RANKS[place] == 0
            typeface = if (isBest) Look.semibold else android.graphics.Typeface.SANS_SERIF
            setTextColor(look.color(Design.Color.text, if (isBest) 1f else Design.Opacity.otherSuggestion))
            setTextDp(Design.Size.suggestionText)
            ellipsize = TextUtils.TruncateAt.MIDDLE
            setPadding(look.round(EDGE), 0, look.round(EDGE), 0)
            setSpokenHint(Strings.Strip.suggestionHint)
        }
    }
    private var shown: List<String> = emptyList()
    private val line = Paint().apply { color = look.color(Design.Color.secondaryText, Design.Opacity.divider) }
    private val measuring = words.map { Paint(it.paint) }
    private var scale = 1f

    init {
        setWillNotDraw(false)
        for (word in words) addView(word, LayoutParams(0, MATCH))
    }

    /** Best first. */
    fun show(best: List<String>) {
        shown = best
        for ((place, view) in words.withIndex()) view.text = best.getOrNull(RANKS[place]).orEmpty()
        share()
        // Android 10 puts the three changes together and leaves out that the words changed. TalkBack then read old ones.
        notifySubtreeAccessibilityStateChanged(this, this, AccessibilityEvent.CONTENT_CHANGE_TYPE_SUBTREE)
        invalidate()
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        if (w != oldw) post(::share)
    }

    private fun share() {
        if (width == 0) return
        val (widths, scale) = split(width.toFloat()) { place, scale ->
            val word = shown.getOrNull(RANKS[place])
            if (word == null) 0f else measuring[place].run {
                textSize = look.px(Design.Size.suggestionText * scale)
                measureText(word) + look.px(2 * EDGE + 1)
            }
        }
        for ((place, view) in words.withIndex()) {
            val width = widths[place].toInt()
            val isShown = width > 0 && place.let { shown.getOrNull(RANKS[it]) } != null
            view.isEnabled = isShown
            view.importantForAccessibility = if (isShown) IMPORTANT_FOR_ACCESSIBILITY_YES else IMPORTANT_FOR_ACCESSIBILITY_NO
            if (scale != this.scale) view.setTextDp(Design.Size.suggestionText * scale)
            if (view.layoutParams.width != width) view.layoutParams = view.layoutParams.apply { this.width = width }
        }
        this.scale = scale
    }

    /**
     * How wide each is, and how large the letters. A third for each. When a word is too long for that, it gets room from the
     * others, and all of them become smaller together. Before they can't be read any more, the last one goes.
     */
    private fun split(room: Float, needed: (place: Int, scale: Float) -> Float): Pair<List<Float>, Float> {
        val third = room / 3
        if (words.indices.none { needed(it, 1f) > third }) return List(3) { third } to 1f
        val target = look.px(Design.Size.touchTarget)
        for (count in minOf(3, shown.size) downTo 1) {
            for (step in 0..7) {
                val scale = 1 - 0.05f * step
                // One word is the best one, which is in the middle.
                val widths = List(3) { if (RANKS[it] < count) maxOf(target, needed(it, scale)) else 0f }
                val left = room - widths.sum()
                if (left >= 0) return widths.map { if (it == 0f) 0f else it + left / count } to scale
            }
        }
        return listOf(0f, room, 0f) to 0.65f // cut off in the middle
    }

    override fun onDraw(canvas: Canvas) {
        val half = look.px(10f)
        for (i in 1..2) if (words[i].isEnabled && words[i - 1].isEnabled) {
            val x = words[i].left.toFloat()
            canvas.drawRect(x - look.px(0.5f), height / 2f - half, x + look.px(0.5f), height / 2f + half, line)
        }
    }

    private companion object {
        /** From the left: the second best, the best, the third. */
        val RANKS = listOf(1, 0, 2)
        const val EDGE = 4f
    }
}

/**
 * ✕ · Raw · Balanced · Polish: writes the last dictation, or what was typed, in another way. What is chosen is filled, and
 * Polish shows how many steps it went: Polish². Also on the voice screen.
 */
@SuppressLint("ViewConstructor")
class StyleRowView(private val look: Look, controller: KeyboardController, feedback: Feedback) : LinearLayout(look.context) {
    private inner class Chip(val style: WritingStyle, val label: TextButton) {
        var ink = 0
        val light: RunningLight = RunningLight { shine() }

        private fun shine() {
            val faded = { x: Float -> Look.faded(ink, light.at(x)) }
            label.paint.shader = if (!light.isOn) null else
                LinearGradient(0f, 0f, label.width.toFloat(), 0f, IntArray(11) { faded(it / 10f) }, null, Shader.TileMode.CLAMP)
            label.invalidate()
        }
    }

    private val close = PressButton(context, press = feedback::button, tap = { controller.styles.close() }).apply {
        setImageDrawable(look.icon(R.drawable.ic_close, look.color(Design.Color.secondaryText)))
        contentDescription = Strings.Strip.closeStyles
        setPadding(look.round(10f), 0, look.round(10f), 0)
    }
    private val chips = WritingStyle.entries.map { style ->
        Chip(style, TextButton(context) {
            feedback.button()
            controller.styles.tap(style)
        }.apply {
            setTextDp(Design.Size.stripText)
            typeface = Look.semibold
            setPadding(look.round(11f), 0, look.round(11f), 0)
            minWidth = look.round(Design.Size.touchTarget)
        })
    }

    init {
        gravity = Gravity.CENTER_VERTICAL
        addView(close, LayoutParams(look.round(Design.Size.stripMic), look.round(Design.Size.touchTarget)))
        for (chip in chips) {
            addView(chip.label, LayoutParams(WRAP, look.round(Design.Size.touchTarget)).apply { marginStart = look.round(Design.Size.chipGap) })
        }
    }

    fun show(row: StyleRow?) {
        for (chip in chips) {
            val isChosen = row?.way == chip.style
            val isWorking = row?.isWorking == true
            val label = chip.label
            chip.ink = look.color(if (isChosen) Design.Color.onAccent else Design.Color.accent)
            chip.light.isOn = isChosen && isWorking
            if (row == null) continue
            val number = row.versions[chip.style]?.size ?: 0
            val name = chip.style.title + if (number > 1) raised(number) else ""
            label.text = name
            label.contentDescription = if (number > 1) Strings.Strip.version(chip.style.title, "$number") else chip.style.title
            label.isSelected = isChosen
            label.isEnabled = !isWorking
            label.alpha = if (isWorking && !isChosen) 0.4f else 1f
            label.setTextColor(chip.ink)
            label.background = look.pill(look.color(Design.Color.accent, if (isChosen) 1f else Design.Opacity.pill),
                margin = (Design.Size.touchTarget - Design.Size.chipHeight) / 2)
            label.setSpokenHint(when (chip.style) {
                WritingStyle.RAW -> if (isChosen) "" else if (row.isTyped) Strings.Strip.typedRawHint else Strings.Strip.rawHint
                WritingStyle.BALANCED -> Strings.Strip.balancedHint
                WritingStyle.POLISH -> Strings.Strip.polishHint
            })
        }
    }

    private fun raised(number: Int) = "$number".map { "⁰¹²³⁴⁵⁶⁷⁸⁹"[it - '0'] }.joinToString("")

    fun neededWidth(): Int {
        val free = MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED)
        return look.round(Design.Size.stripMic) + chips.sumOf { chip ->
            chip.label.measure(free, free)
            chip.label.measuredWidth + look.round(Design.Size.chipGap)
        }
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        for (chip in chips) chip.light.isOn = false
    }
}

/**
 * The three dots, opened: Fix, Clipboard, Undo and Redo in a small container that grows out of them, over the keys. Undo and
 * Redo leave it open for the next tap. A touch anywhere else only closes it.
 */
@SuppressLint("ViewConstructor")
class MenuView(private val look: Look, private val controller: KeyboardController, private val dots: View) : FrameLayout(look.context) {
    private class Option(val button: TextButton, val isOn: (Status) -> Boolean)

    private val options = listOf(
        option(R.drawable.ic_fix, Strings.Strip.fix, { it.canFix }, controller::fix).apply {
            button.contentDescription = Strings.Strip.fixSpoken
            button.setSpokenHint(Strings.Strip.fixHint)
        },
        option(R.drawable.ic_clipboard, Strings.Clipboard.title, { true }, controller::openClipboard),
        option(R.drawable.ic_undo, Strings.Strip.undo, { it.menu?.canUndo == true }, controller::undo),
        option(R.drawable.ic_redo, Strings.Strip.redo, { it.menu?.canRedo == true }, controller::redo),
    )
    private val container = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        background = look.rounded(look.color(Design.Color.popup), Design.Size.stripMic / 2)
        elevation = look.px(8f)
        isClickable = true // a tap between its buttons doesn't close it
        setPadding(0, look.round(4f), 0, look.round(4f))
        for (option in options) addView(option.button, LinearLayout.LayoutParams(MATCH, look.round(Design.Size.touchTarget)))
    }
    private var isClosing = false

    /** Of the three dots. */
    private val place = Rect()

    init {
        setOnClickListener { controller.closeMenu() }
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        ViewCompat.setAccessibilityPaneTitle(container, Strings.Strip.more)
        addView(container, LayoutParams(WRAP, WRAP))
        refresh()
    }

    private fun option(icon: Int, name: String, isOn: (Status) -> Boolean, act: () -> Unit) = Option(
        TextButton(context, act).apply {
            text = name
            setTextDp(Design.Size.suggestionText - 2)
            setTextColor(look.color(Design.Color.text))
            gravity = Gravity.CENTER_VERTICAL or Gravity.START
            val size = look.round(Design.Size.emojiBarSymbol + 4)
            setCompoundDrawables(look.icon(icon, look.color(Design.Color.text)).apply { setBounds(0, 0, size, size) }, null, null, null)
            compoundDrawablePadding = look.round(12f)
            setPadding(look.round(14f), 0, look.round(18f), 0)
        },
        isOn,
    )

    fun refresh() {
        val status = controller.state.status.value
        if (status.menu == null) return // it keeps its look while it closes
        for (option in options) {
            option.button.isEnabled = option.isOn(status)
            option.button.alpha = if (option.button.isEnabled) 1f else 0.35f
        }
    }

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        place.set(0, 0, dots.width, dots.height)
        (parent as ViewGroup).offsetDescendantRectToMyCoords(dots, place)
        val x = maxOf(look.round(4f), place.right - container.measuredWidth)
        val y = look.round(2f)
        container.layout(x, y, x + container.measuredWidth, y + container.measuredHeight)
        container.pivotX = container.measuredWidth - place.width() / 2f
        container.pivotY = place.exactCenterY()
    }

    fun grow() {
        container.alpha = 0f
        container.scaleX = 0.3f
        container.scaleY = 0.3f
        container.animate().alpha(1f).scaleX(1f).scaleY(1f).setDuration(240).setInterpolator(OvershootInterpolator(1.1f))
    }

    /** Touches already go to the keys below it. */
    fun shrink(done: () -> Unit) {
        isClosing = true
        container.animate().alpha(0f).scaleX(0.4f).scaleY(0.4f).setDuration(130).setInterpolator(DecelerateInterpolator()).withEndAction(done)
    }

    override fun dispatchTouchEvent(event: MotionEvent) = !isClosing && super.dispatchTouchEvent(event)
}
