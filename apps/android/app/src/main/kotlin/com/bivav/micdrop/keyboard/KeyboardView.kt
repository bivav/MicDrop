package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.content.Context
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.animation.DecelerateInterpolator
import android.view.animation.OvershootInterpolator
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.children
import com.bivav.micdrop.core.generated.Design
import kotlin.math.roundToInt

/**
 * The whole keyboard: the strip above the keys, and what stands in for them (the voice screen, the emoji panel, emoji
 * search, the clipboard). Emoji search and a copied text that is edited stand in place of the strip and make the keyboard
 * one row taller, so that all the keys stay. Follows the state of [controller].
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
    private val strip = StripView(look, controller, feedback) { (panel as? ClipboardPanelView)?.ask() }
    private val grid = KeyGridView(look, controller, feedback, switchKeyboard, chooseKeyboard)
    private val voice = VoiceView(look, controller, feedback).apply { isShown(false) }

    /** The emoji panel, emoji search or the clipboard, while it is open. */
    private var panel: View? = null
    private var editor: ClipEditorView? = null
    private var menu: MenuView? = null
    private var screen = Screen.KEYS

    /** Android's own bar below the keyboard. */
    var bottomInset = 0
        private set

    init {
        setBackgroundColor(look.color(Design.Color.panel))
        clipChildren = false // the bubble over a key of the top row rises over the strip
        addView(strip)
        addView(grid)
        addView(voice)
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
            voice.refresh()
        }
        state.status.onChange = {
            strip.refresh()
            voice.refresh()
            showMenu()
            (panel as? EmojiPanelView)?.refresh()
        }
        state.suggestions.onChange = strip::showSuggestions
        state.emojiQuery.onChange = { (panel as? EmojiSearchView)?.refresh() }
        state.copied.onChange = {
            strip.refresh()
            (panel as? ClipboardPanelView)?.refresh()
        }
        state.draft.onChange = { showEditor() }
        state.levels.onChange = voice::showLevels
        state.screen.onChange = { show(it, moves = isAttachedToWindow && Look.moves) }
        strip.showSuggestions(state.suggestions.value)
        voice.showLevels(state.levels.value)
    }

    fun cancelTouches() = grid.cancelTouches()

    /** While the voice screen fades away, touches already go to the keys below it. */
    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) voice.takesTouches = screen == Screen.VOICE
        return super.dispatchTouchEvent(event)
    }

    /** For pictures. */
    fun holdWave(seconds: Double) = voice.holdWave(seconds)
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

    private fun show(now: Screen, moves: Boolean) {
        val before = screen
        screen = now
        strip.refresh()
        if ((before == Screen.VOICE) != (now == Screen.VOICE) || !moves) showVoice(now == Screen.VOICE, moves)
        if (before != now || !moves) {
            grid.cancelTouches()
            panel?.let(::removeView)
            panel = when (now) {
                Screen.EMOJI -> EmojiPanelView(look, controller, feedback, isKnownEmoji)
                Screen.EMOJI_SEARCH -> EmojiSearchView(look, controller, feedback, isKnownEmoji)
                Screen.CLIPBOARD -> ClipboardPanelView(look, controller, feedback)
                Screen.KEYS, Screen.VOICE, Screen.CLIPBOARD_EDIT -> null
            }?.also { addView(it, indexOfChild(grid)) } // below the keys, so that their bubbles rise over the results
            if (moves) panel?.apply { alpha = 0f }?.animate()?.alpha(1f)?.setDuration(150)
        }
        grid.isShown(now != Screen.EMOJI && now != Screen.CLIPBOARD)
        strip.visibility = if (now == Screen.EMOJI_SEARCH || editor != null) INVISIBLE else VISIBLE
        grid.refresh()
    }

    /** The keys go into the mic and the voice screen rises, or the other way round. */
    private fun showVoice(shows: Boolean, moves: Boolean) {
        grid.melt(shows, moves)
        voice.animate().cancel()
        strip.animate().cancel()
        if (!moves) {
            voice.isShown(shows)
            voice.alpha = 1f
            voice.scaleX = 1f
            voice.scaleY = 1f
            strip.alpha = if (shows) 0f else 1f
            return
        }
        if (shows) {
            voice.isShown(true)
            voice.alpha = 0f
            voice.scaleX = 0.96f
            voice.scaleY = 0.96f
            strip.animate().alpha(0f).setDuration(200)
            voice.animate().alpha(1f).scaleX(1f).scaleY(1f).setStartDelay(140).setDuration(Design.Time.voiceIn)
                .setInterpolator(OvershootInterpolator(0.8f)).withEndAction(null)
        } else {
            strip.animate().alpha(1f).setDuration(Design.Time.voiceOut)
            voice.animate().alpha(0f).scaleX(0.97f).scaleY(0.97f).setStartDelay(0).setDuration(Design.Time.voiceOut)
                .setInterpolator(DecelerateInterpolator()).withEndAction { if (screen != Screen.VOICE) voice.isShown(false) }
        }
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
        measure(voice, height)
        val tall = tallStrip
        panel?.let { if (it != tall) measure(it, keys) }
        tall?.let { measure(it, strip + row) }
        for (view in children) if (view is MenuView) measure(view, height)
        setMeasuredDimension(width, height + bottomInset + if (tall == null) 0 else row)
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val tall = tallStrip
        val top = (tall ?: strip).measuredHeight
        fun place(view: View, y: Int) = view.layout(0, y, view.measuredWidth, y + view.measuredHeight)
        place(strip, 0)
        place(grid, top)
        place(voice, 0)
        panel?.let { place(it, if (it == tall) 0 else top) }
        editor?.let { place(it, 0) }
        for (view in children) if (view is MenuView) place(view, 0)
    }
}
