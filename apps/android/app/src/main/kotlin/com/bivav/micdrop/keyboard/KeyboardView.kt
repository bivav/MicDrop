package com.bivav.micdrop.keyboard

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import androidx.core.animation.doOnEnd
import androidx.core.view.isVisible
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.children
import androidx.core.view.doOnPreDraw
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.mochi.MochiView
import com.bivav.micdrop.mochi.WaveMotion
import kotlin.math.roundToInt

/**
 * The whole keyboard: the strip above the keys, and what stands in for them (the emoji panel, emoji search, the
 * clipboard). Emoji search and a copied text that is edited stand in place of the strip and make the keyboard
 * one row taller, so that all the keys stay. Follows the state of [controller].
 *
 * Without keys it is only its bar, and grows for what needs room: the three dots open upwards, over a bar that stays where it is. The
 * clipboard and all the keys come from below it, and the bar moves along.
 */
@SuppressLint("ViewConstructor")
class KeyboardView(
    context: Context,
    private val controller: KeyboardController,
    private val isKnownEmoji: (String) -> Boolean,
    switchKeyboard: () -> Unit,
    chooseKeyboard: () -> Unit,
    private val openSettings: () -> Unit,
    private val feedback: Feedback = context as Feedback,
) : ViewGroup(context) {
    private val look = Look(context)
    private val motion = WaveMotion()
    private val strip = StripView(look, controller, feedback, motion) { (panel as? ClipboardPanelView)?.ask() }
    private val grid = KeyGridView(look, controller, feedback, switchKeyboard, chooseKeyboard)
    private val micFirst = MicFirstStage(this, look, controller.state, strip.mic, grid, motion, feedback, { panel as? BigMicView }, { strip.isVisible })
    private val stage = MochiStage(this, look, controller.state, strip.mic, grid, motion, feedback, standsAside = { micFirst.isInCharge })

    /** The emoji panel, emoji search or the clipboard, while it is open. */
    private var panel: View? = null
    private var editor: ClipEditorView? = null
    private var menu: MenuView? = null

    /** The field a text was edited in, which becomes its card again when the panel is back. */
    private var landing: Pair<String, Seen>? = null
    private var screen = Screen.KEYS

    /** Only the bar is there. It grows before anything comes, and shrinks once that has gone. */
    private var isLow = false

    /** What [isLow] will be. */
    private var goesLow = false
    private var wasWithoutKeys = false

    /** How far the bar, and what is below it, are from their places. */
    private var away = 0f
        set(value) {
            field = value
            for (view in listOfNotNull(strip, grid, panel, leaving)) view.translationY = value
            stage.barMoved()
            invalidate()
        }
    private var sliding: ValueAnimator? = null

    /** What stood in for the keys and goes down with the bar. */
    private var leaving: View? = null
    private val ground = Paint().apply { color = look.color(Design.Color.panel) }

    /** Android's own bar below the keyboard. */
    var bottomInset = 0
        private set

    init {
        setWillNotDraw(false)
        clipChildren = false // the bubble over a key of the top row rises over the strip
        addView(strip)
        addView(grid)
        ViewCompat.setOnApplyWindowInsetsListener(this) { _, insets ->
            val bottom = insets.getInsets(WindowInsetsCompat.Type.navigationBars() or WindowInsetsCompat.Type.mandatorySystemGestures()).bottom
            if (bottom != bottomInset) {
                bottomInset = bottom
                requestLayout()
            }
            insets
        }
        follow()
        showEditor()
        showMenu()
        show(controller.state.screen.value, moves = false)
    }

    /** A new view takes over from the old one when the phone turns or goes dark. */
    private fun follow() {
        val state = controller.state
        state.keys.onChange = {
            grid.refresh()
            if (state.isBare) strip.refresh() // what Return does here
        }
        state.withoutKeys.onChange = {
            strip.refresh()
            fit()
        }
        state.status.onChange = {
            strip.refresh()
            micFirst.follow()
            stage.follow()
            showMenu()
            fit()
            (panel as? EmojiPanelView)?.refresh()
            (panel as? BigMicView)?.refresh()
        }
        state.suggestions.onChange = strip::showSuggestions
        state.emojiQuery.onChange = { (panel as? EmojiSearchView)?.refresh() }
        state.copied.onChange = {
            strip.refresh()
            (panel as? ClipboardPanelView)?.refresh()
        }
        state.draft.onChange = { showEditor() }
        state.screen.onChange = { show(it, moves = isAttachedToWindow && Look.moves) }
        strip.showSuggestions(state.suggestions.value)
    }

    fun cancelTouches() = grid.cancelTouches()

    /** The view stays while the keyboard is closed. */
    fun isShown(isShown: Boolean) {
        micFirst.isShown = isShown
        stage.isShown = isShown
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        micFirst.follow()
        stage.follow() // it may listen already: the phone was turned
    }

    override fun onDetachedFromWindow() {
        micFirst.close()
        stage.close()
        super.onDetachedFromWindow()
    }

    /** For pictures. */
    fun holdClip(place: Int) = (panel as ClipboardPanelView).holdItem(place)

    private fun showMenu() {
        val isOpen = controller.state.status.value.menu != null
        val open = menu
        if (isOpen && open == null) {
            children.filterIsInstance<MenuView>().toList().forEach(::removeView) // it was still closing
            menu = MenuView(look, controller, strip.dots, openSettings).also {
                addView(it)
                if (isAttachedToWindow && Look.moves) it.grow()
            }
        } else if (!isOpen && open != null) {
            menu = null
            if (isAttachedToWindow && Look.moves) open.shrink { removeView(open) } else removeView(open)
        }
        menu?.refresh()
    }

    private fun showEditor() {
        val isEditing = controller.state.draft.value != null
        if (isEditing == (editor != null)) {
            editor?.refresh()
            return
        }
        val moves = isAttachedToWindow && Look.moves
        landing = editor?.takeIf { moves }?.let { old -> old.seen()?.let { old.id to it } }
        val card = controller.state.draft.value?.takeIf { moves }?.let { (panel as? ClipboardPanelView)?.seen(it.id) }
        editor?.let(::removeView)
        editor = if (isEditing) ClipEditorView(look, controller, feedback).also { addView(it, indexOfChild(grid)) } else null
        editor?.let { editor ->
            if (card != null) fly(card, { editor.seen() }, before = { editor.hasField(false) }) { editor.hasField(true) }
        }
        strip.visibility = if (isEditing) INVISIBLE else VISIBLE
        requestLayout()
    }

    /** [from] becomes what [to] is, once that has its place. The keyboard may be higher or lower then. */
    private fun fly(from: Seen, to: () -> Seen?, before: () -> Unit, after: () -> Unit) {
        val flight = Flight(look, from)
        val height = height
        addView(flight)
        before()
        fun end() {
            after()
            post { removeView(flight) }
        }
        flight.doOnPreDraw {
            val place = to()
            if (place == null) end() else flight.goes(place, rise = this.height - height, ::end)
        }
    }

    private fun show(now: Screen, moves: Boolean) {
        val before = screen
        screen = now
        strip.refresh()
        if (before != now || !moves) {
            grid.cancelTouches()
            leaving?.let(::removeView)
            leaving = panel.takeIf { moves && now == Screen.KEYS && controller.state.isBare }
            if (leaving == null) panel?.let(::removeView)
            // From the key area the keys come by forming, from where Mochi is.
            if (moves && before == Screen.MIC && now == Screen.KEYS) micFirst.keysFormFrom().let { (x, y) -> grid.form(x, y) }
            panel = when (now) {
                Screen.EMOJI -> EmojiPanelView(look, controller, feedback, isKnownEmoji)
                Screen.EMOJI_SEARCH -> EmojiSearchView(look, controller, feedback, isKnownEmoji)
                Screen.CLIPBOARD -> ClipboardPanelView(look, controller, feedback, strip.bin)
                Screen.MIC -> BigMicView(look, controller, feedback, motion, micFirst.floor) { grid.keyFrames }
                Screen.KEYS, Screen.CLIPBOARD_EDIT -> null
            }?.also {
                // Below the keys, so that their bubbles rise over the results. The big mic covers them.
                addView(it, if (it is BigMicView) indexOfChild(grid) + 1 else indexOfChild(grid))
            }
            if (moves && !isLow) panel?.apply { alpha = 0f }?.animate()?.alpha(1f)?.setDuration(150)
            val field = landing
            (panel as? ClipboardPanelView)?.let { panel ->
                if (field != null) fly(field.second, { panel.seen(field.first) }, before = { panel.waitFor(field.first) }) { panel.show() }
            }
            landing = null
        }
        strip.visibility = if (now == Screen.EMOJI_SEARCH || editor != null) INVISIBLE else VISIBLE
        fit()
        showGrid()
        grid.refresh()
        if (before != now) micFirst.moved(before, now, moves)
    }

    private fun showGrid() = grid.isShown(screen != Screen.EMOJI && screen != Screen.CLIPBOARD && screen != Screen.MIC && !isLow && leaving == null)

    // Without keys

    /** As tall as what is there needs. */
    private fun fit() {
        val state = controller.state
        val isLowNext = state.isBare && state.screen.value == Screen.KEYS
        val isOn = state.withoutKeys.value.isOn
        // The switch was turned, or the keyboard is closed: nobody sees it change
        val moves = isAttachedToWindow && Look.moves && stage.isShown && isOn == wasWithoutKeys
        wasWithoutKeys = isOn
        if (isLowNext == goesLow) return
        goesLow = isLowNext
        grid.cancelTouches()
        sliding?.cancel()
        if (!moves) return rest()
        if (isLow) {
            isLow = false
            requestLayout()
            away = way
        }
        leaving?.takeIf { !goesLow }?.let(::removeView)
        if (!goesLow) leaving = null
        showGrid()
        sliding = ValueAnimator.ofFloat(away, if (goesLow) way else 0f).apply {
            duration = SLIDE.milliseconds
            interpolator = SLIDE
            addUpdateListener { away = it.animatedValue as Float }
            doOnEnd { if (sliding === it) rest() }
            start()
        }
    }

    /** Everything is where it stays. */
    private fun rest() {
        sliding = null
        isLow = goesLow
        leaving?.let(::removeView)
        leaving = null
        away = 0f
        showGrid()
        requestLayout()
    }

    /** From the place of the bar above the keys to where it is without them. */
    private val way get() = fullHeight - (look.round(Design.Size.strip) + look.round(Design.Size.bareKeyboard)) / 2f

    /** What is on its way down takes no touches. */
    override fun onInterceptTouchEvent(event: MotionEvent) = goesLow && !isLow && event.y > strip.y + strip.height

    /** Nothing is there yet above the bar on its way up. */
    override fun onDraw(canvas: Canvas) = canvas.drawRect(0f, away, width.toFloat(), height.toFloat(), ground)

    // Layout

    /** What is in place of the strip, one row taller than that. */
    private val tallStrip get() = editor ?: panel as? EmojiSearchView

    private val designHeight = Design.Size.strip + Design.Size.keyRows * Design.Size.keyRow

    /** With keys, and without the row more. On its side a phone is hardly taller than that: it leaves room for the app. */
    private val fullHeight get() = minOf(look.px(designHeight), resources.displayMetrics.heightPixels * 0.52f).roundToInt()

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = MeasureSpec.getSize(widthMeasureSpec)
        val height = fullHeight
        val strip = look.round(Design.Size.strip)
        fun measure(view: View, h: Int) = view.measure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(h, MeasureSpec.EXACTLY))
        val keys = height - strip
        val row = (keys / Design.Size.keyRows).roundToInt()
        val bar = look.round(Design.Size.bareKeyboard)
        measure(this.strip, if (isLow) bar else strip)
        measure(grid, keys)
        val tall = tallStrip
        panel?.let { if (it != tall) measure(it, keys) }
        tall?.let { measure(it, strip + row) }
        val menu = children.firstNotNullOfOrNull { it as? MenuView }
        val all = if (isLow) maxOf(bar, minOf(menu?.bareHeight ?: 0, height)) else height + if (tall == null) 0 else row
        for (view in children) if (view.isOverAll) measure(view, if (view is MochiView) maxOf(all, height) + bottomInset else all) // always as tall, or its picture is stretched
        setMeasuredDimension(width, all + bottomInset)
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val tall = tallStrip
        val top = (tall ?: strip).measuredHeight
        fun place(view: View, y: Int) = view.layout(0, y, view.measuredWidth, y + view.measuredHeight)
        place(strip, if (isLow) height - bottomInset - strip.measuredHeight else 0)
        place(grid, top)
        panel?.let { place(it, if (it == tall) 0 else top) }
        editor?.let { place(it, 0) }
        for (view in children) if (view.isOverAll) place(view, 0)
        stage.barMoved()
    }

    private val View.isOverAll get() = this is MenuView || this is MochiView || this is Flight

    private companion object {
        /** How the iPhone's keys come and go. */
        val SLIDE = Spring(0.42, 0.04)
    }
}
