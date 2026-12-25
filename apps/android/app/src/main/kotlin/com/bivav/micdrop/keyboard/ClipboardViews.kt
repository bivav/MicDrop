package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.text.LineBreaker
import android.text.TextUtils
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityEvent
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Space
import android.widget.TextView
import androidx.core.graphics.withTranslation
import androidx.core.view.ViewCompat
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.bivav.micdrop.R
import com.bivav.micdrop.core.Clip
import com.bivav.micdrop.core.ThemeColor
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import kotlin.math.roundToInt

private const val MATCH = ViewGroup.LayoutParams.MATCH_PARENT
private const val WRAP = ViewGroup.LayoutParams.WRAP_CONTENT

/** One copied text. A tap types it, and holding it offers more. */
@SuppressLint("ViewConstructor", "AppCompatCustomView")
private class ClipCell(private val look: Look, private val feedback: Feedback, tap: () -> Unit, private val hold: () -> Unit) : TextView(look.context) {
    private val presses = Presses(this, press = {}, release = {}, Design.Time.clipHold, ::held, tap = {
        feedback.key()
        tap()
    })
    private val padding = look.round(Design.Size.clipPadding)
    private val star = look.icon(R.drawable.ic_star_on, look.color(Design.Color.secondaryText))
        .apply { look.round(Design.Size.clipStar + 2).let { setBounds(0, 0, it, it) } } // the drawing has a margin

    init {
        setTextDp(Design.Size.clipText)
        setTextColor(look.color(Design.Color.text))
        maxLines = Design.Size.clipLines.toInt()
        ellipsize = TextUtils.TruncateAt.END
        isClickable = true
        background = look.rounded(look.color(Design.Color.key), Design.Size.clipCorner)
        setSpokenHint(Strings.Clipboard.typeHint)
        // For TalkBack. A finger's hold is told by presses.
        setOnLongClickListener {
            held()
            true
        }
    }

    private fun held() {
        feedback.button()
        hold()
    }

    fun show(clip: Clip) {
        text = clip.text
        isSelected = clip.isFavourite
        // The star stands in the corner, beside the text.
        setPadding(padding, look.round(7f), padding + if (clip.isFavourite) star.bounds.width() else 0, look.round(7f))
        invalidate()
    }

    override fun getAccessibilityClassName(): CharSequence = android.widget.Button::class.java.name

    @SuppressLint("ClickableViewAccessibility") // Presses calls performClick
    override fun onTouchEvent(event: MotionEvent) = presses.onTouch(event)

    override fun performClick(): Boolean {
        super.performClick()
        presses.click()
        return true
    }

    override fun setPressed(pressed: Boolean) {
        super.setPressed(pressed)
        background?.setTint(look.color(if (pressed) Design.Color.keyPressed else Design.Color.key))
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        presses.end()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        if (!isSelected) return
        canvas.withTranslation(width - look.px(7f) - star.bounds.width(), look.px(7f)) { star.draw(this) }
    }
}

/**
 * Stands in for the keys. The strip above has the way back, the bin and the mic.
 *
 * ```
 *  Favourites
 *  [12 Example St…] [Thanks, I'll…]    two columns, scrolling up and down
 *  Recent
 *  [Meeting moved…] [https://…    ]
 * ```
 * Until copies are kept, it says what that does, with a button that turns it on. Exists only while open.
 */
@SuppressLint("ViewConstructor")
class ClipboardPanelView(private val look: Look, private val controller: KeyboardController, private val feedback: Feedback) : FrameLayout(look.context) {
    private sealed interface Row {
        data class Heading(val title: String) : Row
        data class Item(val clip: Clip) : Row

        /** [isAlone]: it has the whole panel. */
        data class Offer(val isAlone: Boolean) : Row
        data object Empty : Row
    }

    private val clips get() = controller.clips
    private var rows: List<Row> = emptyList()
    private val adapter = Adapter()
    private val list = RecyclerView(context).apply {
        layoutManager = GridLayoutManager(context, COLUMNS).apply {
            spanSizeLookup = object : GridLayoutManager.SpanSizeLookup() {
                override fun getSpanSize(position: Int) = if (rows[position] is Row.Item) 1 else COLUMNS
            }
        }
        itemAnimator = null
        val inset = look.round(Design.Size.clipGap) / 2
        setPadding(inset, 0, inset, inset)
        clipToPadding = false
    }

    /** The menu of an item, or the question. Covers the panel, so that a tap anywhere else closes it. */
    private var cover: View? = null

    init {
        setBackgroundColor(look.color(Design.Color.panel))
        list.adapter = adapter
        addView(list, LayoutParams(MATCH, MATCH))
        refresh()
    }

    @SuppressLint("NotifyDataSetChanged") // rare, and small
    fun refresh() {
        val copied = controller.state.copied.value
        val favourites = copied.list?.favourites.orEmpty()
        val recent = copied.list?.recent.orEmpty()
        val isEmpty = favourites.isEmpty() && recent.isEmpty()
        val now = buildList {
            if (copied.list == null) return@buildList
            if (!copied.isOn) add(Row.Offer(isAlone = isEmpty)) else if (isEmpty) add(Row.Empty)
            for ((title, clips) in listOf(Strings.Clipboard.favourites to favourites, Strings.Clipboard.recent to recent)) {
                if (clips.isEmpty()) continue
                add(Row.Heading(title))
                clips.mapTo(this) { Row.Item(it) }
            }
        }
        if (now == rows) return
        rows = now
        adapter.notifyDataSetChanged()
    }

    private class Holder<V : View>(val shown: V) : RecyclerView.ViewHolder(shown)

    private inner class Adapter : RecyclerView.Adapter<Holder<*>>() {
        override fun getItemCount() = rows.size

        override fun getItemViewType(position: Int) = when (rows[position]) {
            is Row.Heading -> HEADING
            is Row.Item -> ITEM
            is Row.Offer -> OFFER
            Row.Empty -> EMPTY
        }

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): Holder<*> {
            val gap = look.round(Design.Size.clipGap) / 2
            fun params(height: Int, margin: Int = gap) = RecyclerView.LayoutParams(MATCH, height).apply { setMargins(gap, margin, gap, margin) }
            return when (viewType) {
                ITEM -> {
                    lateinit var holder: Holder<ClipCell>
                    fun clip() = (rows.getOrNull(holder.bindingAdapterPosition) as? Row.Item)?.clip
                    val cell = ClipCell(look, feedback, tap = { clip()?.let(clips::type) }, hold = { clip()?.let { offer(it, holder.shown) } })
                    holder = Holder(cell.apply { layoutParams = params(look.round(Design.Size.clipHeight)) })
                    holder
                }
                HEADING -> Holder(heading().apply { layoutParams = params(WRAP) })
                OFFER -> Holder(offerToKeep().apply { layoutParams = params(WRAP) })
                else -> Holder(note(Strings.Clipboard.empty).apply { layoutParams = params(MATCH) })
            }
        }

        override fun onBindViewHolder(holder: Holder<*>, position: Int) {
            when (val row = rows[position]) {
                is Row.Heading -> (holder.shown as TextView).text = row.title
                is Row.Item -> (holder.shown as ClipCell).show(row.clip)
                is Row.Offer -> holder.shown.layoutParams.height = if (row.isAlone) MATCH else WRAP
                Row.Empty -> Unit
            }
        }
    }

    private fun heading() = TextView(context).apply {
        setTextDp(Design.Size.clipTitleText)
        typeface = Look.semibold
        setTextColor(look.color(Design.Color.secondaryText))
        setPadding(look.round(5f), look.round(2f), 0, 0)
        ViewCompat.setAccessibilityHeading(this, true)
    }

    private fun note(words: String) = TextView(context).apply {
        text = words
        setTextDp(Design.Size.clipText)
        setTextColor(look.color(Design.Color.secondaryText))
        gravity = Gravity.CENTER
    }

    /** What keeping copies does, with a button that turns it on. */
    private fun offerToKeep() = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER
        setPadding(look.round(24f), look.round(8f), look.round(24f), look.round(8f))
        addView(note(Strings.Clipboard.off).apply {
            setTextDp(Design.Size.suggestionText)
            typeface = Look.semibold
            setTextColor(look.color(Design.Color.text))
        })
        addView(note(Strings.Clipboard.offHint), LinearLayout.LayoutParams(WRAP, WRAP).apply { topMargin = look.round(6f) })
        addView(pill(Strings.Clipboard.turnOn, isMain = true) { clips.turnOn() },
            LinearLayout.LayoutParams(WRAP, look.round(Design.Size.touchTarget)).apply { topMargin = look.round(12f) })
    }

    private fun pill(name: String, isMain: Boolean, tap: () -> Unit) = TextButton(context) {
        feedback.button()
        tap()
    }.apply {
        text = name
        setTextDp(Design.Size.stripButtonText)
        typeface = Look.semibold
        setTextColor(look.color(if (isMain) Design.Color.onAccent else Design.Color.accent))
        background = look.pill(look.color(Design.Color.accent, if (isMain) 1f else Design.Opacity.sideButton), margin = 2f)
        setPadding(look.round(20f), 0, look.round(20f), 0)
    }

    // What can be done with an item

    private fun offer(clip: Clip, cell: View) {
        val beside = Rect(0, 0, cell.width, cell.height).also { offsetDescendantRectToMyCoords(cell, it) }
        val menu = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            choice(if (clip.isFavourite) R.drawable.ic_star_on else R.drawable.ic_star,
                if (clip.isFavourite) Strings.Clipboard.unfavourite else Strings.Clipboard.favourite) { clips.setFavourite(clip, !clip.isFavourite) }
            choice(R.drawable.ic_edit, Strings.Clipboard.edit) { clips.edit(clip) }
            choice(R.drawable.ic_bin, Strings.Clipboard.delete) { clips.delete(clip) }
        }
        cover(menu, beside)
    }

    private fun LinearLayout.choice(icon: Int, name: String, act: () -> Unit) {
        val button = TextButton(context) {
            feedback.key()
            uncover()
            act()
        }.apply {
            text = name
            setTextDp(Design.Size.suggestionText - 2)
            setTextColor(look.color(Design.Color.text))
            gravity = Gravity.CENTER_VERTICAL or Gravity.START
            val size = look.round(Design.Size.emojiBarSymbol + 4)
            setCompoundDrawables(look.icon(icon, look.color(Design.Color.text)).apply { setBounds(0, 0, size, size) }, null, null, null)
            compoundDrawablePadding = look.round(12f)
            setPadding(look.round(14f), 0, look.round(18f), 0)
        }
        addView(button, LinearLayout.LayoutParams(MATCH, look.round(Design.Size.touchTarget)))
    }

    /** The bin asks first. */
    fun ask() {
        val question = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            val margin = look.round(16f)
            setPadding(margin, margin, margin, look.round(12f))
            addView(note(Strings.Clipboard.clearQuestion).apply {
                setTextDp(Design.Size.suggestionText - 1)
                typeface = Look.medium
                setTextColor(look.color(Design.Color.text))
            }, LinearLayout.LayoutParams(MATCH, WRAP))
            val buttons = LinearLayout(context).apply {
                addView(pill(Strings.Clipboard.cancel, isMain = false, ::uncover), LinearLayout.LayoutParams(0, MATCH, 1f))
                addView(Space(context), LinearLayout.LayoutParams(look.round(8f), 1))
                addView(pill(Strings.Clipboard.clear, isMain = true) {
                    uncover()
                    clips.clear()
                }, LinearLayout.LayoutParams(0, MATCH, 1f))
            }
            addView(buttons, LinearLayout.LayoutParams(look.round(230f), look.round(Design.Size.touchTarget)).apply { topMargin = look.round(14f) })
        }
        cover(question, beside = null)
    }

    private fun cover(bubble: View, beside: Rect?) {
        uncover()
        cover = Cover(look, bubble, beside, ::uncover).also { addView(it, LayoutParams(MATCH, MATCH)) }
    }

    private fun uncover() {
        cover?.let(::removeView)
        cover = null
    }

    /** For pictures. */
    fun holdItem(place: Int) {
        val at = rows.indices.filter { rows[it] is Row.Item }[place]
        list.findViewHolderForAdapterPosition(at)?.let { offer((rows[at] as Row.Item).clip, it.itemView) }
    }

    private companion object {
        const val COLUMNS = 2
        const val HEADING = 0
        const val ITEM = 1
        const val OFFER = 2
        const val EMPTY = 3
    }
}

/**
 * A bubble over the panel, next to what it is about ([beside]): below, above or at its side.
 * Without that, in the middle. A tap outside it closes it.
 */
@SuppressLint("ViewConstructor")
private class Cover(private val look: Look, private val bubble: View, private val beside: Rect?, close: () -> Unit) : FrameLayout(look.context) {
    init {
        setOnClickListener { close() }
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        bubble.background = look.rounded(look.color(Design.Color.popup), Design.Size.clipCorner + 2)
        bubble.elevation = look.px(8f)
        bubble.isClickable = true // a tap between its buttons doesn't close it
        addView(bubble, LayoutParams(WRAP, WRAP))
    }

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        val margin = look.round(4f)
        val w = bubble.measuredWidth
        val h = bubble.measuredHeight
        fun within(at: Int, size: Int, room: Int) = at.coerceIn(margin, maxOf(margin, room - size - margin))
        val x: Int
        val y: Int
        if (beside == null) {
            x = (width - w) / 2
            y = (height - h) / 2
        } else {
            val below = beside.bottom + margin
            val above = beside.top - margin - h
            val fits = below + h <= height - margin || above >= margin
            x = within(when {
                fits -> beside.centerX() - w / 2
                beside.centerX() < width / 2 -> beside.right + margin
                else -> beside.left - margin - w
            }, w, width)
            y = within(if (!fits) beside.centerY() - h / 2 else if (above >= margin && below + h > height - margin) above else below, h, height)
        }
        bubble.layout(x, y, x + w, y + h)
    }
}

/**
 * A copied text while it is edited, in place of the strip and one more row. The keys below type into it. Exists only while
 * editing.
 *
 * ```
 *  ✕  Edit                          ✓
 *  [Meeting moved to 4 pm on Friday| ]
 * ```
 */
@SuppressLint("ViewConstructor")
class ClipEditorView(private val look: Look, private val controller: KeyboardController, private val feedback: Feedback) : LinearLayout(look.context) {
    private val field = DraftView(look) { controller.clips.moveCursor(it) }
    private val scroll = WholeLines(field, room = look.px(Design.Size.clipGap)).apply {
        isFillViewport = true // a tap below the text counts too
        background = look.rounded(look.color(Design.Color.key), Design.Size.clipCorner)
        clipToOutline = true
        addView(field, LayoutParams(MATCH, WRAP))
    }
    private val cancel = button(R.drawable.ic_close, Strings.Clipboard.cancel, Design.Color.key, Design.Color.text) { controller.clips.stopEditing() }
    private val save = button(R.drawable.ic_check, Strings.Clipboard.save, Design.Color.accent, Design.Color.onAccent) { controller.clips.save() }

    init {
        orientation = VERTICAL
        val side = look.round(Design.Size.stripPadding)
        val gap = look.round(Design.Size.stripButtonGap)
        setPadding(side, 0, side, look.round(Design.Size.clipGap))
        setBackgroundColor(look.color(Design.Color.panel))
        val size = look.round(Design.Size.stripMic)
        val bar = LinearLayout(context).apply {
            gravity = Gravity.CENTER_VERTICAL
            addView(cancel, LayoutParams(size, size))
            addView(look.stripTitle(Strings.Clipboard.edit), LayoutParams(0, MATCH, 1f).apply { setMargins(gap, 0, gap, 0) })
            addView(save, LayoutParams(size, size))
        }
        addView(bar, LayoutParams(MATCH, look.round(Design.Size.strip)))
        addView(scroll, LayoutParams(MATCH, 0, 1f))
        refresh()
    }

    private fun button(icon: Int, name: String, fill: ThemeColor, ink: ThemeColor, tap: () -> Unit) =
        PressButton(context, press = feedback::button, tap = { tap() }).apply {
            background = look.pill(look.color(fill))
            setImageDrawable(look.icon(icon, look.color(ink)))
            contentDescription = name
            val margin = look.round((Design.Size.stripMic - Design.Size.stripMicSymbol - 4) / 2) // the drawing has a margin
            setPadding(margin, margin, margin, margin)
        }

    fun refresh() {
        val draft = controller.state.draft.value ?: return
        save.isEnabled = draft.canBeSaved
        save.alpha = if (save.isEnabled) 1f else Design.Opacity.disabledMic
        field.show(draft)
        scroll.post(::showCursor)
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        super.onLayout(changed, l, t, r, b)
        if (changed) showCursor()
    }

    private fun showCursor() {
        val line = field.cursorLine() ?: return
        val shown = scroll.height - scroll.paddingTop - scroll.paddingBottom
        if (line.top < scroll.scrollY) scroll.scrollTo(0, line.top)
        else if (line.bottom > scroll.scrollY + shown) scroll.scrollTo(0, line.bottom - shown)
    }
}

/** Shows as many whole lines of [text] as fit, with about [room] above and below: one that is cut off is hard to read. */
@SuppressLint("ViewConstructor")
private class WholeLines(private val text: TextView, private val room: Float) : ScrollView(text.context) {
    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val height = MeasureSpec.getSize(heightMeasureSpec)
        val lines = maxOf(1, ((height - 2 * room) / text.lineHeight).roundToInt())
        val rest = maxOf(0, height - lines * text.lineHeight)
        setPadding(0, rest / 2, 0, rest - rest / 2)
        super.onMeasure(widthMeasureSpec, heightMeasureSpec)
    }
}

/** The text with the cursor in it. A tap moves the cursor. */
@SuppressLint("ViewConstructor", "AppCompatCustomView")
private class DraftView(look: Look, private val moveCursor: (Int) -> Unit) : TextView(look.context) {
    private var cursor = 0
    private val half = look.px(1f)
    private val ink = Paint().apply { color = look.color(Design.Color.accent) }
    private var touchedAt: Int? = null

    init {
        setTextDp(Design.Size.clipEditorText)
        setTextColor(look.color(Design.Color.text))
        breakStrategy = LineBreaker.BREAK_STRATEGY_SIMPLE // the lines above stay as they are while typing
        setPadding(look.round(Design.Size.clipPadding), 0, look.round(Design.Size.clipPadding), 0)
        // Every line as high as the next, also with an emoji or Nepali in it, so that whole ones fit.
        includeFontPadding = false
        isFallbackLineSpacing = false
        setSpokenHint(Strings.Clipboard.field)
        setOnClickListener {
            touchedAt?.let(moveCursor)
            touchedAt = null
        }
    }

    fun show(draft: Draft) {
        if (text.toString() != draft.text) {
            text = draft.text
            // Android 10 can lose this when the keys change with it, and TalkBack would read the old text.
            sendAccessibilityEvent(AccessibilityEvent.TYPE_VIEW_TEXT_CHANGED)
        }
        cursor = draft.cursor
        invalidate()
    }

    /** Where the cursor's line is, from the top of this view. Null before there is one. */
    fun cursorLine(): Rect? {
        val layout = layout ?: return null
        val line = layout.getLineForOffset(minOf(cursor, text.length))
        return Rect(0, layout.getLineTop(line) + totalPaddingTop, width, layout.getLineBottom(line) + totalPaddingTop)
    }

    @SuppressLint("ClickableViewAccessibility") // the click follows
    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_UP) touchedAt = getOffsetForPosition(event.x, event.y)
        return super.onTouchEvent(event)
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val line = cursorLine() ?: return
        val x = layout.getPrimaryHorizontal(minOf(cursor, text.length)) + totalPaddingLeft
        canvas.drawRect(x - half, line.top.toFloat(), x + half, line.bottom.toFloat(), ink)
    }
}
