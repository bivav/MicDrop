package com.bivav.micdrop.keyboard

import android.animation.TimeInterpolator
import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.LinearGradient
import android.graphics.Outline
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.Shader
import android.graphics.drawable.Drawable
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.TextUtils
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.view.animation.DecelerateInterpolator
import android.view.animation.LinearInterpolator
import android.view.animation.OvershootInterpolator
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.animation.doOnEnd
import androidx.core.graphics.withTranslation
import androidx.core.view.ViewCompat
import androidx.core.view.isVisible
import com.bivav.micdrop.core.WritingLanguage
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.mochi.WaveMotion
import kotlin.math.abs

private const val MATCH = LinearLayout.LayoutParams.MATCH_PARENT
private const val WRAP = LinearLayout.LayoutParams.WRAP_CONTENT

/**
 * Above the keys: the pill, or suggestions while typing, or the row for what was said or typed. Then the star that opens the
 * row, the three dots and the mic. While it listens and writes: the pill, ✕ and the mic. Over the clipboard panel: the way back, its name, the bin ([askToClear]) and the mic.
 */
@SuppressLint("ViewConstructor")
class StripView(
    private val look: Look, private val controller: KeyboardController, feedback: Feedback, motion: WaveMotion, askToClear: () -> Unit,
) : LinearLayout(look.context) {
    private val suggestions = SuggestionBar(look, controller.typing::pickSuggestion)
    private val styles = StyleRowView(look, controller, feedback)
    private val cancel = circle(LineIcon.X, Strings.Voice.cancel, feedback, controller.dictation::cancel)
    private val back = circle(LineIcon.CHEVRON_LEFT, Strings.Clipboard.close, feedback, controller.clips::hide, Design.Size.iconKey)
    private val title = look.stripTitle(Strings.Clipboard.title)
    private val pill = TextButton(context, controller::nextStyle).apply {
        setTextDp(Design.Size.stripButtonText)
        typeface = Look.semibold
        setTextColor(look.color(Design.Color.text))
        background = Glass(look)
        isGlass = true
        setCompoundDrawables(SparkDrawable(look), null, null, null)
        compoundDrawablePadding = look.round(4f)
        setPadding(look.round(10f), 0, look.round(13f), 0)
        setSpokenHint(Strings.Level.switchHint)
    }
    private val message = TextView(context).apply {
        setTextDp(Design.Size.stripText)
        setTextColor(look.color(Design.Color.secondaryText))
        maxLines = 2
        ellipsize = TextUtils.TruncateAt.END
        gravity = Gravity.CENTER_VERTICAL or Gravity.START
    }

    /** The menu of the clipboard grows out of it, and the cards fly into it. */
    val bin = circle(LineIcon.TRASH_2, Strings.Clipboard.clear, feedback, askToClear)
    private val star = circle(LineIcon.SPARKLES, Strings.Strip.rewrite, feedback = null, controller::openStyles).apply {
        setSpokenHint(Strings.Strip.rewriteHint)
    }

    /** Where the menu opens. */
    val dots = DotsButton(look, controller::openMenu)
    val mic = MicButton(look, controller, feedback, motion)

    init {
        orientation = HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        clipChildren = false // the shadows below the buttons
        setPadding(look.round(Design.Size.stripPadding), 0, look.round(Design.Size.stripPadding), 0)
        val gap = look.round(Design.Size.stripButtonGap)
        val button = look.round(Design.Size.stripMic)
        addView(back, LayoutParams(button, MATCH).apply { marginEnd = gap })
        addView(title, LayoutParams(0, MATCH, 1f))
        addView(pill, LayoutParams(WRAP, MATCH).apply { marginEnd = gap })
        addView(suggestions, LayoutParams(0, MATCH, 1f))
        addView(styles, LayoutParams(0, MATCH, 1f))
        addView(message, LayoutParams(0, MATCH, 1f))
        for (view in listOf(bin, star, dots, cancel)) addView(view, LayoutParams(button, MATCH).apply { marginStart = gap })
        addView(mic, LayoutParams(WRAP, MATCH).apply { marginStart = gap })
        refresh()
    }

    private fun circle(icon: LineIcon, name: String, feedback: Feedback?, tap: () -> Unit, size: Float = Design.Size.icon) =
        PressButton(context, press = { feedback?.button() }, tap = { tap() }).apply {
            setImageDrawable(look.icon(icon, look.color(Design.Color.text), size))
            background = Glass(look)
            isGlass = true
            contentDescription = name
        }

    private fun PressButton.isOn(isOn: Boolean) {
        isEnabled = isOn
        imageAlpha = if (isOn) 255 else (255 * Design.Opacity.disabledMic).toInt()
    }

    fun refresh() {
        val status = controller.state.status.value
        val hasPanel = controller.state.screen.value == Screen.CLIPBOARD
        val suggests = controller.state.showsSuggestions && !hasPanel
        val mic = status.mic
        val isIdle = mic == Mic.Idle && !status.isBusy
        val row = status.row.takeIf { isIdle && !hasPanel }
        suggestions.isShown(suggests)
        styles.comes(row != null)
        styles.show(row)
        cancel.comes(status.isBusy)
        back.comes(hasPanel && !status.isBusy)
        pill.comes(status.isBusy || isIdle && !suggests && !hasPanel && row == null)
        pill.text = status.shownStyle.title
        pill.contentDescription = Strings.Level.spoken(status.shownStyle.title)
        pill.isEnabled = !status.isStarting && mic != Mic.Processing && (mic as? Mic.Recording)?.isRaw != true

        val words = when (mic) {
            is Mic.NeedsSetup -> mic.message
            is Mic.Message -> mic.text
            else -> "" // room between the two sides
        }
        message.text = words
        message.isShown(!suggests && row == null && !(hasPanel && words.isEmpty()))
        title.isShown(hasPanel && words.isEmpty())

        bin.comes(hasPanel && !status.isBusy)
        bin.isOn(controller.state.copied.value.list?.recent?.isNotEmpty() == true)

        // Also while a message shows, so that nothing moves.
        val hasRoom = !hasPanel && !status.isBusy
        star.comes(hasRoom && row == null && (mic !is Mic.NeedsSetup || suggests))
        star.isOn(isIdle && status.canRewrite && !status.isFixing || suggests && status.canRewrite)
        dots.comes(hasRoom && !status.isPassword && (controller.state.offersMenu || mic is Mic.Message) && (row == null || fits(styles)))
        dots.show(isOn = controller.state.offersMenu && !status.isWriting, isFixing = status.isFixing)
        this.mic.refresh()
    }

    /** On a small phone there is no room for the dots beside the row. */
    private fun fits(row: StyleRowView): Boolean {
        val width = if (width > 0) width else resources.displayMetrics.widthPixels
        val buttons = 2 * (Design.Size.stripMic + Design.Size.stripButtonGap)
        return row.neededWidth() <= width - paddingStart - paddingEnd - look.round(buttons)
    }

    fun showSuggestions(words: List<String>) = suggestions.show(words)
}

/** The line around a star with four points, on the pill: the one in Lucide's `sparkles`. */
private class SparkDrawable(look: Look) : Drawable() {
    private val size = look.round(Design.Size.iconSmall)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = look.px(Design.Size.iconStroke)
        strokeJoin = Paint.Join.ROUND
        color = look.color(Design.Color.text)
    }
    private val star = Path().apply {
        val long = look.px(6f)
        val middle = long / 4
        val bend = middle + 0.35f * (long - middle)
        moveTo(0f, -long)
        // From one point in to the middle and out to the next
        for ((cos, sin) in listOf(1f to 0f, 0f to 1f, -1f to 0f, 0f to -1f)) {
            fun x(x: Float, y: Float) = cos * x - sin * y
            fun y(x: Float, y: Float) = sin * x + cos * y
            quadTo(x(0.6f * middle, -bend), y(0.6f * middle, -bend), x(middle, -middle), y(middle, -middle))
            quadTo(x(bend, -0.6f * middle), y(bend, -0.6f * middle), x(long, 0f), y(long, 0f))
        }
        close()
    }

    init {
        setBounds(0, 0, size, size)
    }

    override fun draw(canvas: Canvas) = canvas.withTranslation(bounds.exactCenterX(), bounds.exactCenterY()) { drawPath(star, paint) }
    override fun getIntrinsicWidth() = size
    override fun getIntrinsicHeight() = size
    override fun setAlpha(alpha: Int) = Unit
    override fun setColorFilter(filter: ColorFilter?) = Unit

    @Deprecated("Android asks for it")
    override fun getOpacity() = PixelFormat.TRANSLUCENT
}

/** The three dots. Light runs along them while Fix, which is behind them, corrects. */
@SuppressLint("ViewConstructor")
class DotsButton(private val look: Look, private val tap: () -> Unit) : View(look.context) {
    private val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = look.color(Design.Color.text) }
    private val light = RunningLight { invalidate() }

    /** As in Lucide's `ellipsis`. */
    private val gap = look.px(Design.Size.icon * 7 / 24)
    private val radius = look.px(Design.Size.icon / 24 + Design.Size.iconStroke / 2)
    private var isFixing = false

    init {
        background = Glass(look)
        contentDescription = Strings.Strip.more
        setOnClickListener { tap() }
    }

    fun show(isOn: Boolean, isFixing: Boolean) {
        isEnabled = isOn
        this.isFixing = isFixing
        contentDescription = if (isFixing) Strings.Strip.fixing else Strings.Strip.more
        light.isOn = isFixing
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        for (i in 0..2) {
            dot.alpha = if (isFixing) (255 * light.at((i + 0.5f) / 3)).toInt() else if (isEnabled) 255 else (255 * Design.Opacity.disabledMic).toInt()
            canvas.drawCircle(width / 2f + (i - 1) * gap, height / 2f, radius, dot)
        }
    }

    override fun setPressed(pressed: Boolean) {
        if (pressed != isPressed) givesIn(pressed)
        super.setPressed(pressed)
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
 * Polish shows how many steps it went: Polish².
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
        setImageDrawable(look.icon(LineIcon.X, look.color(Design.Color.secondaryText)))
        contentDescription = Strings.Strip.closeStyles
        background = Glass(look)
        isGlass = true
    }
    private val chips = WritingStyle.entries.map { style ->
        Chip(style, TextButton(context) {
            feedback.button()
            controller.styles.tap(style)
        }.apply {
            setTextDp(Design.Size.stripButtonText)
            typeface = Look.semibold
            isGlass = true
            setPadding(look.round(11f), 0, look.round(11f), 0)
            minWidth = look.round(Design.Size.touchTarget)
        })
    }

    init {
        gravity = Gravity.CENTER_VERTICAL
        clipChildren = false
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
            chip.ink = look.color(if (isChosen) Design.Color.onAccent else Design.Color.text)
            chip.light.isOn = isChosen && isWorking
            if (row == null) continue
            val number = row.versions[chip.style]?.size ?: 0
            val name = chip.style.title + if (number > 1) raised(number) else ""
            label.text = name
            label.contentDescription = if (number > 1) Strings.Strip.version(chip.style.title, "$number") else chip.style.title
            label.isSelected = isChosen
            label.isEnabled = !isWorking
            label.setTextColor(Look.faded(chip.ink, if (isWorking && !isChosen) 0.4f else 1f))
            label.background = Glass(look, look.color(if (isChosen) Design.Color.accent else Design.Color.barGlass))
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
 * The three dots, opened: Fix, Clipboard, Undo and Redo in a small container that grows out of them, over the keys, and below
 * a line the language dictations are written in. That one puts the languages in the place of the rest. Undo and Redo leave it
 * open for the next tap. A touch anywhere else only closes it.
 */
@SuppressLint("ViewConstructor")
class MenuView(private val look: Look, private val controller: KeyboardController, private val dots: View) : FrameLayout(look.context) {
    private class Option(val button: TextButton, val isOn: (Status) -> Boolean)

    private val options = listOf(
        option(LineIcon.SPELL_CHECK, Strings.Strip.fix, { it.canFix }, controller::fix).apply {
            button.contentDescription = Strings.Strip.fixSpoken
            button.setSpokenHint(Strings.Strip.fixHint)
        },
        option(LineIcon.COPY, Strings.Clipboard.title, { true }, controller::openClipboard),
        option(LineIcon.UNDO_2, Strings.Strip.undo, { it.menu?.canUndo == true }, controller::undo),
        option(LineIcon.REDO_2, Strings.Strip.redo, { it.menu?.canRedo == true }, controller::redo),
    )

    /** What is chosen is small below its name. */
    private val language = row(controller::showLanguages).apply {
        val arrow = look.icon(LineIcon.CHEVRON_RIGHT, look.color(Design.Color.secondaryText))
        setCompoundDrawables(look.icon(LineIcon.LANGUAGES, look.color(Design.Color.text)), null, arrow, null)
        maxLines = 2
        contentDescription = Strings.Settings.writesIn
        setPadding(paddingLeft, 0, look.round(10f), 0)
    }
    private val languages = (listOf(null) + WritingLanguage.entries).map { which -> which to row { controller.write(which) }.apply { text = nameOf(which) } }
    private val first = column(options.map { it.button }, listOf(language))
    private val second = column(listOf(languages.first().second), languages.drop(1).map { it.second })

    /** All rows are higher than the keys when the phone lies on its side, and the languages always are. */
    private val scroll = ScrollView(context).apply {
        isVerticalScrollBarEnabled = false
        clipToOutline = true
        outlineProvider = object : ViewOutlineProvider() {
            override fun getOutline(view: View, outline: Outline) = outline.setRoundRect(0, 0, view.width, view.height, look.px(Design.Size.stripMic / 2))
        }
        addView(FrameLayout(context).apply {
            setPadding(0, look.round(4f), 0, look.round(4f))
            addView(first, LayoutParams(WRAP, WRAP))
            addView(second, LayoutParams(WRAP, WRAP))
        })
    }
    private val container = FrameLayout(context).apply {
        background = Glass(look, height = 0f)
        isClickable = true // a tap between its buttons doesn't close it
        addView(scroll, LayoutParams(WRAP, WRAP))
    }
    private var showsLanguages = false
    private var isClosing = false

    /** Of the three dots. */
    private val place = Rect()

    init {
        setOnClickListener { controller.closeMenu() }
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        clipChildren = false
        ViewCompat.setAccessibilityPaneTitle(container, Strings.Strip.more)
        second.isVisible = false
        addView(container, LayoutParams(WRAP, WRAP).apply { bottomMargin = look.round(6f) })
        refresh()
    }

    private fun option(icon: LineIcon, name: String, isOn: (Status) -> Boolean, act: () -> Unit) = Option(
        row(act).apply {
            text = name
            setCompoundDrawables(look.icon(icon, look.color(Design.Color.text)), null, null, null)
        },
        isOn,
    )

    private fun row(act: () -> Unit) = TextButton(context, act).apply {
        setTextDp(Design.Size.suggestionText - 2)
        setTextColor(look.color(Design.Color.text))
        gravity = Gravity.CENTER_VERTICAL or Gravity.START
        compoundDrawablePadding = look.round(12f)
        setPadding(look.round(14f), 0, look.round(18f), 0)
    }

    /** Rows, a line, and more rows. */
    private fun column(rows: List<View>, more: List<View>) = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        val high = look.round(Design.Size.touchTarget)
        for (row in rows) addView(row, LinearLayout.LayoutParams(MATCH, high))
        val line = FrameLayout(context).apply { setBackgroundColor(look.color(Design.Color.secondaryText, Design.Opacity.divider)) }
        val (side, above) = look.round(14f) to look.round(4f)
        addView(line, LinearLayout.LayoutParams(MATCH, look.round(1f)).apply { setMargins(side, above, side, above) })
        for (row in more) addView(row, LinearLayout.LayoutParams(MATCH, high))
    }

    private fun nameOf(language: WritingLanguage?) = language?.title ?: Strings.Settings.spokenLanguage

    fun refresh() {
        val status = controller.state.status.value
        if (status.menu == null) return // it keeps its look while it closes
        for (option in options) {
            option.button.isEnabled = option.isOn(status)
            option.button.alpha = if (option.button.isEnabled) 1f else 0.35f
        }
        val chosen = nameOf(status.writesIn)
        language.text = SpannableStringBuilder(Strings.Settings.writesIn).append("\n").apply {
            val start = length
            append(chosen)
            setSpan(RelativeSizeSpan(0.8f), start, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            setSpan(ForegroundColorSpan(look.color(Design.Color.secondaryText)), start, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        ViewCompat.setStateDescription(language, chosen)
        if (status.menu.showsLanguages != showsLanguages) showLanguages(status.menu.showsLanguages, status.writesIn)
    }

    private fun showLanguages(shows: Boolean, chosen: WritingLanguage?) {
        showsLanguages = shows
        first.isVisible = !shows
        second.isVisible = shows
        ViewCompat.setAccessibilityPaneTitle(container, if (shows) Strings.Settings.writesIn else Strings.Strip.more)
        for ((which, row) in languages) {
            row.isSelected = which == chosen
            // The names stay below each other
            val tick = look.icon(LineIcon.CHECK, look.color(Design.Color.text)).apply { alpha = if (which == chosen) 255 else 0 }
            row.setCompoundDrawables(tick, null, null, null)
        }
        scroll.post {
            val row = languages.first { it.first == chosen }.second
            scroll.scrollTo(0, if (shows) row.bottom + look.round(20f) - scroll.height else 0)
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
        become(1f, Spring(0.42, 0.3).milliseconds, Spring(0.42, 0.3))
    }

    /** Touches already go to the keys below it. */
    fun shrink(done: () -> Unit) {
        isClosing = true
        if (!showsLanguages) become(0f, 130, DecelerateInterpolator())
        container.animate().alpha(0f).scaleX(0.4f).scaleY(0.4f).setDuration(130).setInterpolator(DecelerateInterpolator()).withEndAction(done)
    }

    override fun dispatchTouchEvent(event: MotionEvent) = !isClosing && super.dispatchTouchEvent(event)

    // Each dot becomes an icon

    private val signs = listOf(LineIcon.COPY, LineIcon.UNDO_2, LineIcon.REDO_2).map { look.icon(it, look.color(Design.Color.text)) }
    private val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = look.color(Design.Color.text) }

    /** 0: dots, 1: icons. */
    private var become = 0f
    private var becoming: ValueAnimator? = null
    private val seat = Rect()

    private fun become(goal: Float, milliseconds: Long, how: TimeInterpolator) {
        becoming?.cancel()
        // Those of the rows wait until these are there.
        for (option in options.drop(1)) option.button.compoundDrawables[0]?.alpha = 0
        becoming = ValueAnimator.ofFloat(become, goal).apply {
            duration = milliseconds
            interpolator = how
            addUpdateListener {
                become = it.animatedValue as Float
                invalidate()
            }
            doOnEnd {
                if (becoming !== it) return@doOnEnd
                becoming = null
                for (option in options.drop(1)) option.button.compoundDrawables[0]?.alpha = 255
                invalidate()
            }
            start()
        }
    }

    override fun dispatchDraw(canvas: Canvas) {
        super.dispatchDraw(canvas)
        if (becoming == null) return
        val seen = become.coerceIn(0f, 1f)
        val size = look.px(Design.Size.icon)
        for ((i, sign) in signs.withIndex()) {
            val row = options[i + 1].button
            seat.set(0, 0, row.width, row.height)
            offsetDescendantRectToMyCoords(row, seat)
            val fromX = place.exactCenterX() + (i - 1) * size * 7 / 24 // as in Lucide's `ellipsis`
            val fromY = place.exactCenterY()
            val x = fromX + (seat.left + row.paddingLeft + size / 2 - fromX) * become
            val y = fromY + (seat.exactCenterY() - fromY) * become
            dot.alpha = (255 * (1 - seen)).toInt()
            canvas.drawCircle(x, y, (size * 2 / 24 + look.px(Design.Size.iconStroke)) / 2 * (1 + 1.4f * seen), dot)
            sign.alpha = (255 * seen * row.alpha).toInt()
            canvas.withTranslation(x - size / 2, y - size / 2) {
                val scale = 0.2f + 0.8f * become
                scale(scale, scale, size / 2, size / 2)
                sign.draw(this)
            }
        }
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        becoming?.cancel()
    }
}
