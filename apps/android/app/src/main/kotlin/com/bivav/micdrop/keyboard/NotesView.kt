package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.content.Context
import android.view.Gravity
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.bivav.micdrop.R
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.keyboard.Notes.Companion.hasFailed
import kotlin.math.roundToInt

/**
 * Voice notes that were shared to MicDrop, above the strip: they are read while the answer is typed or said. As high as
 * their words, up to `voiceNoteLines`. The rest scrolls.
 *
 * ```
 *  ıl|ı Voice note · 7 s            ✕
 *  Bholi aaija na, 5 baje tira.
 * ```
 */
@SuppressLint("ViewConstructor")
class NotesView(private val look: Look, private val controller: KeyboardController, feedback: Feedback) : FrameLayout(look.context) {
    private val title = look.stripTitle("").apply {
        setTextDp(Design.Size.stripText)
        setTextColor(look.color(Design.Color.secondaryText))
        val size = look.round(ICON)
        setCompoundDrawablesRelative(look.icon(R.drawable.ic_wave, look.color(Design.Color.secondaryText)).apply { setBounds(0, 0, size, size) }, null, null, null)
        compoundDrawablePadding = look.round(Design.Size.stripButtonGap)
    }
    private val retry = TextButton(context) {
        feedback.button()
        controller.notes.retry()
    }.apply {
        text = Strings.History.retry
        setTextDp(Design.Size.stripButtonText)
        typeface = Look.semibold
        setTextColor(look.color(Design.Color.accent))
        minWidth = look.round(Design.Size.touchTarget)
    }
    private val close = PressButton(context, press = feedback::button, tap = { controller.notes.close() }).apply {
        setImageDrawable(look.icon(R.drawable.ic_close, look.color(Design.Color.text)))
        contentDescription = Strings.VoiceNote.close
        val margin = look.round((Design.Size.touchTarget - Design.Size.stripMicSymbol) / 2)
        setPadding(margin, margin, margin, margin)
    }
    private val words = TextView(context).apply {
        setTextDp(Design.Size.voiceNoteText)
        setTextColor(look.color(Design.Color.text))
        // Every line as high as the next, also with an emoji or Nepali in it, so that whole ones fit.
        includeFontPadding = false
        isFallbackLineSpacing = false
        setPadding(0, 0, look.round(SIDE), 0)
    }
    private val scroll = Lines(context)

    /** How high it may be. */
    var room = Int.MAX_VALUE

    init {
        val margin = look.round(Design.Size.stripPadding)
        val size = look.round(Design.Size.touchTarget)
        val head = LinearLayout(context).apply {
            gravity = Gravity.CENTER_VERTICAL
            addView(title, LinearLayout.LayoutParams(0, MATCH_PARENT, 1f))
            addView(retry, LinearLayout.LayoutParams(WRAP_CONTENT, size))
            addView(close, LinearLayout.LayoutParams(size, size))
        }
        val card = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            background = look.rounded(look.color(Design.Color.key), Design.Size.clipCorner)
            setPadding(look.round(SIDE), 0, 0, look.round(BELOW))
            addView(head, LinearLayout.LayoutParams(MATCH_PARENT, size))
            addView(scroll.apply { addView(words, LayoutParams(MATCH_PARENT, WRAP_CONTENT)) }, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        }
        setPadding(margin, look.round(Design.Size.clipGap), margin, look.round(Design.Size.clipGap))
        addView(card, LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        words.accessibilityLiveRegion = ACCESSIBILITY_LIVE_REGION_POLITE
        refresh()
    }

    fun refresh() {
        val notes = controller.state.notes.value
        title.text = Notes.title(notes)
        words.text = Notes.words(notes)
        retry.isShown(notes.any { it.hasFailed })
    }

    /** Whole lines, as many as there is [room] for, at least one. */
    private inner class Lines(context: Context) : ScrollView(context) {
        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            val above = 2 * look.round(Design.Size.clipGap) + look.round(Design.Size.touchTarget) + look.round(BELOW)
            val lines = ((room - above) / words.lineHeight).coerceIn(1, Design.Size.voiceNoteLines.roundToInt())
            super.onMeasure(widthMeasureSpec, MeasureSpec.makeMeasureSpec(lines * words.lineHeight, MeasureSpec.AT_MOST))
        }
    }

    private companion object {
        const val SIDE = 13f // not in shared/design: as on the iPhone, inside the card
        const val BELOW = 12f // not in shared/design: as on the iPhone, inside the card
        const val ICON = 16f // not in shared/design: the size of a drawing
    }
}
