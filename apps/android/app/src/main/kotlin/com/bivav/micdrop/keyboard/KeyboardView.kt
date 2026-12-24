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
import com.bivav.micdrop.core.generated.Design
import kotlin.math.roundToInt

/**
 * The whole keyboard: the strip above the keys, and what stands in for them (the voice screen, the emoji panel, emoji
 * search). Follows the state of [controller].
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
    private val strip = StripView(look, controller, feedback)
    private val grid = KeyGridView(look, controller, feedback, switchKeyboard, chooseKeyboard)
    private val voice = VoiceView(look, controller, feedback).apply { isShown(false) }

    /** The emoji panel or emoji search, while it is open. */
    private var emoji: View? = null
    private var screen = Screen.KEYS

    /** Android's own bar below the keyboard. */
    private var bottomInset = 0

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
        }
        state.suggestions.onChange = strip::showSuggestions
        state.emojiQuery.onChange = { (emoji as? EmojiSearchView)?.refresh() }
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

    private fun show(now: Screen, moves: Boolean) {
        val before = screen
        screen = now
        strip.refresh()
        if ((before == Screen.VOICE) != (now == Screen.VOICE) || !moves) showVoice(now == Screen.VOICE, moves)
        val opensEmoji = now == Screen.EMOJI || now == Screen.EMOJI_SEARCH
        if (before != now || !moves) {
            grid.cancelTouches()
            emoji?.let(::removeView)
            emoji = when (now) {
                Screen.EMOJI -> EmojiPanelView(look, controller, feedback, isKnownEmoji)
                Screen.EMOJI_SEARCH -> EmojiSearchView(look, controller, feedback, isKnownEmoji)
                else -> null
            }?.also { addView(it, indexOfChild(grid)) } // below the keys, so that their bubbles rise over the results
            if (opensEmoji && moves) emoji?.apply { alpha = 0f }?.animate()?.alpha(1f)?.setDuration(150)
        }
        grid.isShown(now != Screen.EMOJI)
        strip.visibility = if (now == Screen.EMOJI_SEARCH) INVISIBLE else VISIBLE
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

    private val designHeight = Design.Size.strip + Design.Size.keyRows * Design.Size.keyRow

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = MeasureSpec.getSize(widthMeasureSpec)
        // On its side a phone is hardly taller than the keyboard: leave room for the app.
        val height = minOf(look.px(designHeight), resources.displayMetrics.heightPixels * 0.62f).roundToInt()
        val strip = look.round(Design.Size.strip)
        fun measure(view: View, h: Int) = view.measure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(h, MeasureSpec.EXACTLY))
        measure(this.strip, strip)
        measure(grid, height - strip)
        measure(voice, height)
        emoji?.let { measure(it, if (it is EmojiSearchView) strip + searchRow(height - strip) else height - strip) }
        setMeasuredDimension(width, height + bottomInset)
    }

    private fun searchRow(keys: Int) = (keys / Design.Size.keyRows).roundToInt()

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val top = strip.measuredHeight
        fun place(view: View, y: Int) = view.layout(0, y, view.measuredWidth, y + view.measuredHeight)
        place(strip, 0)
        place(grid, top)
        place(voice, 0)
        emoji?.let { place(it, if (it is EmojiSearchView) 0 else top) }
    }
}
