package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.text.LineBreaker
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.TextPaint
import android.text.TextUtils
import android.text.style.AbsoluteSizeSpan
import android.text.style.ForegroundColorSpan
import android.text.style.TypefaceSpan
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
import androidx.recyclerview.widget.DiffUtil
import androidx.recyclerview.widget.RecyclerView
import androidx.recyclerview.widget.StaggeredGridLayoutManager
import com.bivav.micdrop.core.Clip
import com.bivav.micdrop.core.ThemeColor
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings
import kotlin.math.roundToInt

private const val MATCH = ViewGroup.LayoutParams.MATCH_PARENT
private const val WRAP = ViewGroup.LayoutParams.WRAP_CONTENT

/** One copied text: a card as high as its text. A tap types it, and holding it offers more. */
@SuppressLint("ViewConstructor", "AppCompatCustomView")
private class ClipCell(private val look: Look, private val feedback: Feedback, tap: () -> Unit, private val hold: () -> Unit) : TextView(look.context) {
    private val presses = Presses(this, press = {}, release = {}, Design.Time.clipHold, ::held, tap = {
        feedback.key()
        tap()
    })
    private val side = look.round(Design.Size.clipCardSide)
    private val above = look.round(Design.Size.clipCardAbove)
    private val star = look.icon(LineIcon.STAR, look.color(Design.Color.text), Design.Size.iconSmall, isChosen = true)
    private var isFavourite = false
    private val glass = Glass(look, look.color(Design.Color.key), height = 0f, Design.Size.clipCorner, hasShadow = false)

    init {
        setTextColor(look.color(Design.Color.text))
        gravity = Gravity.CENTER_VERTICAL
        includeFontPadding = false
        minHeight = look.round(Design.Size.clipCardLowest)
        isClickable = true
        background = glass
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

    /** The start of the text, below its name. */
    private var below: String? = null
    private val small = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        color = look.color(Design.Color.secondaryText)
        textSize = look.px(Design.Size.clipCardSmall)
        typeface = Typeface.SANS_SERIF
    }
    private val smallLine = (small.fontMetrics.descent - small.fontMetrics.ascent).roundToInt()

    fun show(clip: Clip) {
        below = null
        clip.name?.let { return show(it, clip) }
        val kind = ClipKind.of(clip.text)
        text = if (kind is ClipKind.Link) link(kind) else if (kind == ClipKind.Text) clip.text else clip.text.trim()
        contentDescription = clip.text
        setTextDp(if (kind == ClipKind.Short) Design.Size.clipCardLarge else Design.Size.clipCardText)
        typeface = if (kind == ClipKind.Text) Typeface.SANS_SERIF else Look.semibold
        maxLines = when (kind) {
            ClipKind.Text -> Design.Size.clipCardLines.toInt()
            is ClipKind.Link -> if (kind.rest.isEmpty()) 1 else 2
            else -> 1
        }
        ellipsize = if (kind == ClipKind.Email || kind == ClipKind.Phone) TextUtils.TruncateAt.MIDDLE else TextUtils.TruncateAt.END
        val sign = when (kind) {
            is ClipKind.Link -> sign(LineIcon.LINK)
            ClipKind.Email -> sign(LineIcon.MAIL)
            ClipKind.Phone -> sign(LineIcon.PHONE)
            is ClipKind.Color -> GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(kind.rgb or (0xFF shl 24)) // not in shared/design: the copied colour itself
                setStroke(1, look.color(Design.Color.text, 0.15f))
                look.round(Design.Size.clipCardStar).let { setBounds(0, 0, it, it) }
            }
            else -> null
        }
        setCompoundDrawables(sign, null, null, null)
        compoundDrawablePadding = if (sign == null) 0 else look.round(Design.Size.clipCardSign - Design.Size.iconSmall)
        end(clip)
    }

    private fun show(name: String, clip: Clip) {
        text = name
        contentDescription = "$name, ${clip.text}"
        setTextDp(Design.Size.clipCardText)
        typeface = Look.semibold
        maxLines = 1
        ellipsize = TextUtils.TruncateAt.END
        setCompoundDrawables(null, null, null, null)
        below = clip.text.trimStart().take(MOST_BELOW).split('\n', '\r').filter { it.isNotEmpty() }.joinToString(" ")
        end(clip)
    }

    private fun end(clip: Clip) {
        isFavourite = clip.isFavourite
        ViewCompat.setStateDescription(this, if (isFavourite) Strings.Clipboard.favourite else null)
        // The star stands in the corner, beside the text.
        setPadding(side, above, side + if (clip.isFavourite) look.round(Design.Size.clipCardStar) else 0, above + if (below == null) 0 else look.round(1f) + smallLine)
        invalidate()
    }

    private fun sign(icon: LineIcon) = look.icon(icon, look.color(Design.Color.secondaryText), Design.Size.iconSmall)

    /** The site, and the rest small below it. */
    private fun link(link: ClipKind.Link) = SpannableStringBuilder(link.site).apply {
        if (link.rest.isEmpty()) return@apply
        append('\n')
        val start = length
        append(link.rest)
        setSpan(AbsoluteSizeSpan(look.round(Design.Size.clipCardSmall)), start, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        setSpan(ForegroundColorSpan(look.color(Design.Color.secondaryText)), start, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        setSpan(TypefaceSpan(Typeface.SANS_SERIF), start, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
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
        if (pressed != isPressed) givesIn(pressed, to = 0.95f)
        super.setPressed(pressed)
        glass.color = look.color(if (pressed) Design.Color.keyPressed else Design.Color.key)
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        presses.end()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        below?.let { text ->
            val shown = TextUtils.ellipsize(text, small, (width - paddingLeft - paddingRight).toFloat(), TextUtils.TruncateAt.END)
            canvas.drawText(shown, 0, shown.length, paddingLeft.toFloat(), height - above - small.fontMetrics.descent, small)
        }
        if (!isFavourite) return
        canvas.withTranslation(width - side - star.bounds.width().toFloat(), above.toFloat()) { star.draw(this) }
    }

    private companion object {
        const val MOST_BELOW = 200
    }
}

/**
 * Stands in for the keys. The strip above has the way back, the bin and the mic.
 *
 * ```
 *  [12 Example St… ★] [Thanks, I'll… ★]    two columns, scrolling up and down, favourites first
 *  [Meeting moved…  ] [🔗 example.com  ]
 *                     [   /menu        ]
 * ```
 * Until copies are kept, it says what that does, with a button that turns it on. Exists only while open.
 */
@SuppressLint("ViewConstructor")
class ClipboardPanelView(private val look: Look, private val controller: KeyboardController, private val feedback: Feedback) : FrameLayout(look.context) {
    private sealed interface Row {
        data class Item(val clip: Clip) : Row

        /** [isAlone]: it has the whole panel. */
        data class Offer(val isAlone: Boolean) : Row
        data object Empty : Row
    }

    private val clips get() = controller.clips
    private var rows: List<Row> = emptyList()
    private val adapter = Adapter()
    private val list = RecyclerView(context).apply {
        layoutManager = StaggeredGridLayoutManager(COLUMNS, StaggeredGridLayoutManager.VERTICAL)
        if (!Look.moves) itemAnimator = null
        val inset = look.round(Design.Size.clipCardGap) / 2
        val side = look.round(Design.Size.stripPadding) - inset
        setPadding(side, 0, side, inset)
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

    fun refresh() {
        val copied = controller.state.copied.value
        val favourites = copied.list?.favourites.orEmpty()
        val recent = copied.list?.recent.orEmpty()
        val isEmpty = favourites.isEmpty() && recent.isEmpty()
        val now = buildList {
            if (copied.list == null) return@buildList
            if (!copied.isOn) add(Row.Offer(isAlone = isEmpty)) else if (isEmpty) add(Row.Empty)
            (favourites + recent).mapTo(this) { Row.Item(it) }
        }
        if (now == rows) return
        val before = rows
        rows = now
        // A card glides to its new place.
        DiffUtil.calculateDiff(object : DiffUtil.Callback() {
            override fun getOldListSize() = before.size
            override fun getNewListSize() = now.size
            override fun areItemsTheSame(old: Int, new: Int): Boolean {
                val (a, b) = before[old] to now[new]
                return if (a is Row.Item && b is Row.Item) a.clip.id == b.clip.id else a == b
            }
            override fun areContentsTheSame(old: Int, new: Int) = before[old] == now[new]
        }).dispatchUpdatesTo(adapter)
        if (before.isNotEmpty() && now.firstOrNull() != before.firstOrNull()) list.scrollToPosition(0)
    }

    private class Holder<V : View>(val shown: V) : RecyclerView.ViewHolder(shown)

    private inner class Adapter : RecyclerView.Adapter<Holder<*>>() {
        override fun getItemCount() = rows.size

        override fun getItemViewType(position: Int) = when (rows[position]) {
            is Row.Item -> ITEM
            is Row.Offer -> OFFER
            Row.Empty -> EMPTY
        }

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): Holder<*> {
            val gap = look.round(Design.Size.clipCardGap) / 2
            fun params(height: Int, isWide: Boolean = true) = StaggeredGridLayoutManager.LayoutParams(MATCH, height).apply {
                setMargins(gap, gap, gap, gap)
                isFullSpan = isWide
            }
            return when (viewType) {
                ITEM -> {
                    lateinit var holder: Holder<ClipCell>
                    fun clip() = (rows.getOrNull(holder.bindingAdapterPosition) as? Row.Item)?.clip
                    val cell = ClipCell(look, feedback, tap = { clip()?.let(clips::type) }, hold = { clip()?.let { offer(it, holder.shown) } })
                    holder = Holder(cell.apply { layoutParams = params(WRAP, isWide = false) })
                    holder
                }
                OFFER -> Holder(offerToKeep().apply { layoutParams = params(WRAP) })
                else -> Holder(nothing(Strings.Clipboard.emptyTitle, Strings.Clipboard.empty).apply { layoutParams = params(MATCH) })
            }
        }

        override fun onBindViewHolder(holder: Holder<*>, position: Int) {
            when (val row = rows[position]) {
                is Row.Item -> (holder.shown as ClipCell).show(row.clip)
                is Row.Offer -> holder.shown.layoutParams.height = if (row.isAlone) MATCH else WRAP
                Row.Empty -> Unit
            }
        }
    }

    private fun note(words: String) = TextView(context).apply {
        text = words
        setTextDp(Design.Size.clipText)
        setTextColor(look.color(Design.Color.secondaryText))
        gravity = Gravity.CENTER
    }

    /** Why nothing is there. */
    private fun nothing(title: String, words: String) = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER
        setPadding(look.round(24f), look.round(8f), look.round(24f), look.round(8f))
        val picture = look.icon(LineIcon.COPY, look.color(Design.Color.secondaryText), Design.Size.iconLarge)
        addView(note(title).apply {
            setTextDp(Design.Size.clipEditorText)
            typeface = Look.semibold
            setTextColor(look.color(Design.Color.text))
            setCompoundDrawables(null, picture, null, null)
            compoundDrawablePadding = look.round(8f)
        })
        addView(note(words), LinearLayout.LayoutParams(WRAP, WRAP).apply { topMargin = look.round(6f) })
    }

    /** What keeping copies does, with a button that turns it on. */
    private fun offerToKeep() = nothing(Strings.Clipboard.off, Strings.Clipboard.offHint).apply {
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
        setTextColor(look.color(if (isMain) Design.Color.onAccent else Design.Color.text))
        background = look.pill(look.color(Design.Color.accent, if (isMain) 1f else Design.Opacity.sideButton), margin = 2f)
        setPadding(look.round(20f), 0, look.round(20f), 0)
    }

    // What can be done with an item

    private fun offer(clip: Clip, cell: View) {
        val beside = Rect(0, 0, cell.width, cell.height).also { offsetDescendantRectToMyCoords(cell, it) }
        val menu = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            choice(if (clip.isFavourite) LineIcon.STAR_OFF else LineIcon.STAR,
                if (clip.isFavourite) Strings.Clipboard.unfavourite else Strings.Clipboard.favourite) { clips.setFavourite(clip, !clip.isFavourite) }
            choice(LineIcon.PENCIL, Strings.Clipboard.edit) { clips.edit(clip) }
            choice(LineIcon.TRASH_2, Strings.Clipboard.delete) { clips.delete(clip) }
        }
        cover(menu, beside)
    }

    private fun LinearLayout.choice(icon: LineIcon, name: String, act: () -> Unit) {
        val button = TextButton(context) {
            feedback.key()
            uncover()
            act()
        }.apply {
            text = name
            setTextDp(Design.Size.suggestionText - 2)
            setTextColor(look.color(Design.Color.text))
            gravity = Gravity.CENTER_VERTICAL or Gravity.START
            setCompoundDrawables(look.icon(icon, look.color(Design.Color.text)), null, null, null)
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
        bubble.background = Glass(look, height = 0f)
        clipChildren = false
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
    private val cancel = button(LineIcon.X, Strings.Clipboard.cancel, Design.Color.key, Design.Color.text) { controller.clips.stopEditing() }
    private val save = button(LineIcon.CHECK, Strings.Clipboard.save, Design.Color.accent, Design.Color.onAccent) { controller.clips.save() }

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

    private fun button(icon: LineIcon, name: String, fill: ThemeColor, ink: ThemeColor, tap: () -> Unit) =
        PressButton(context, press = feedback::button, tap = { tap() }).apply {
            background = look.pill(look.color(fill))
            setImageDrawable(look.icon(icon, look.color(ink)))
            contentDescription = name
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
    init {
        isFillViewport = true
    }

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
        gravity = Gravity.CENTER_VERTICAL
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
