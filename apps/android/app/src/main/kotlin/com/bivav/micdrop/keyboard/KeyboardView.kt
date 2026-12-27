package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.content.Context
import android.view.View
import android.view.ViewGroup
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.children
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.mochi.MochiView
import com.bivav.micdrop.mochi.WaveMotion
import kotlin.math.roundToInt

/**
 * The whole keyboard: the strip above the keys, and what stands in for them (the emoji panel, emoji search, the
 * clipboard). Emoji search and a copied text that is edited stand in place of the strip and make the keyboard
 * one row taller, so that all the keys stay. Voice notes are above all of it, and make it as much taller. Follows the state of [controller].
 */
@SuppressLint("ViewConstructor")
class KeyboardView(
    context: Context,
    private val controller: KeyboardController,
    private val isKnownEmoji: (String) -> Boolean,
    switchKeyboard: () -> Unit,
    chooseKeyboard: () -> Unit,
    private val feedback: Feedback = context as Feedback,
) : ViewGroup(context) {
    private val look = Look(context)
    private val motion = WaveMotion()
    private val strip = StripView(look, controller, feedback, motion) { (panel as? ClipboardPanelView)?.ask() }
    private val grid = KeyGridView(look, controller, feedback, switchKeyboard, chooseKeyboard)

    /** How high the voice notes above the strip are. */
    val above: Int get() = strip.top
    internal val stage = MochiStage(this, look, controller.state, strip.mic, grid, motion, feedback)

    /** The emoji panel, emoji search or the clipboard, while it is open. */
    private var panel: View? = null
    private var editor: ClipEditorView? = null
    private var menu: MenuView? = null
    private var notes: NotesView? = null
    private var screen = Screen.KEYS

    /** Android's own bar below the keyboard. */
    var bottomInset = 0
        private set

    init {
        setBackgroundColor(look.color(Design.Color.panel))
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
        showNotes()
        show(controller.state.screen.value, moves = false)
    }

    /** A new view takes over from the old one when the phone turns or goes dark. */
    private fun follow() {
        val state = controller.state
        state.keys.onChange = { grid.refresh() }
        state.status.onChange = {
            strip.refresh()
            stage.follow()
            showMenu()
            showNotes()
            (panel as? EmojiPanelView)?.refresh()
        }
        state.suggestions.onChange = strip::showSuggestions
        state.emojiQuery.onChange = { (panel as? EmojiSearchView)?.refresh() }
        state.copied.onChange = {
            strip.refresh()
            (panel as? ClipboardPanelView)?.refresh()
        }
        state.draft.onChange = {
            showEditor()
            showNotes()
        }
        state.notes.onChange = {
            showNotes()
            notes?.refresh()
        }
        state.screen.onChange = {
            show(it, moves = isAttachedToWindow && Look.moves)
            showNotes()
        }
        strip.showSuggestions(state.suggestions.value)
    }

    fun cancelTouches() = grid.cancelTouches()

    /** The view stays while the keyboard is closed. */
    fun isShown(isShown: Boolean) {
        stage.isShown = isShown
    }

    override fun onDetachedFromWindow() {
        stage.close()
        super.onDetachedFromWindow()
    }

    /** For pictures. */
    fun holdClip(place: Int) = (panel as ClipboardPanelView).holdItem(place)

    private fun showMenu() {
        val isOpen = controller.state.status.value.menu != null
        val open = menu
        if (isOpen && open == null) {
            menu = MenuView(look, controller, strip.dots).also {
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
        editor?.let(::removeView)
        editor = if (isEditing) ClipEditorView(look, controller, feedback).also { addView(it, indexOfChild(grid)) } else null
        strip.visibility = if (isEditing) INVISIBLE else VISIBLE
        requestLayout()
    }

    private fun showNotes() {
        val shows = controller.state.showsNotes
        if (shows == (notes != null)) return
        notes?.let(::removeView)
        notes = if (shows) NotesView(look, controller, feedback).also { addView(it) } else null
        requestLayout()
    }

    private fun show(now: Screen, moves: Boolean) {
        val before = screen
        screen = now
        strip.refresh()
        if (before != now || !moves) {
            grid.cancelTouches()
            panel?.let(::removeView)
            panel = when (now) {
                Screen.EMOJI -> EmojiPanelView(look, controller, feedback, isKnownEmoji)
                Screen.EMOJI_SEARCH -> EmojiSearchView(look, controller, feedback, isKnownEmoji)
                Screen.CLIPBOARD -> ClipboardPanelView(look, controller, feedback)
                Screen.KEYS, Screen.CLIPBOARD_EDIT -> null
            }?.also { addView(it, indexOfChild(grid)) } // below the keys, so that their bubbles rise over the results
            if (moves) panel?.apply { alpha = 0f }?.animate()?.alpha(1f)?.setDuration(150)
        }
        grid.isShown(now != Screen.EMOJI && now != Screen.CLIPBOARD)
        strip.visibility = if (now == Screen.EMOJI_SEARCH || editor != null) INVISIBLE else VISIBLE
        grid.refresh()
    }

    // Layout

    /** What is in place of the strip, one row taller than that. */
    private val tallStrip get() = editor ?: panel as? EmojiSearchView

    private val designHeight = Design.Size.strip + Design.Size.keyRows * Design.Size.keyRow

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = MeasureSpec.getSize(widthMeasureSpec)
        // On its side a phone is hardly taller than the keyboard: leave room for the app, also with one row more.
        val height = minOf(look.px(designHeight), resources.displayMetrics.heightPixels * 0.52f).roundToInt()
        val strip = look.round(Design.Size.strip)
        fun measure(view: View, h: Int) = view.measure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(h, MeasureSpec.EXACTLY))
        val keys = height - strip
        val row = (keys / Design.Size.keyRows).roundToInt()
        measure(this.strip, strip)
        measure(grid, keys)
        val tall = tallStrip
        panel?.let { if (it != tall) measure(it, keys) }
        tall?.let { measure(it, strip + row) }
        for (view in children) if (view is MenuView || view is MochiView) measure(view, strip + keys + if (tall == null) 0 else row)
        notes?.let {
            it.room = (resources.displayMetrics.heightPixels * 0.75f).roundToInt() - height
            it.measure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED))
        }
        setMeasuredDimension(width, (notes?.measuredHeight ?: 0) + height + bottomInset + if (tall == null) 0 else row)
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val tall = tallStrip
        val top = (tall ?: strip).measuredHeight
        val above = notes?.measuredHeight ?: 0
        fun place(view: View, y: Int) = view.layout(0, above + y, view.measuredWidth, above + y + view.measuredHeight)
        notes?.layout(0, 0, width, above)
        place(strip, 0)
        place(grid, top)
        panel?.let { place(it, if (it == tall) 0 else top) }
        editor?.let { place(it, 0) }
        for (view in children) if (view is MenuView || view is MochiView) place(view, 0)
    }
}
