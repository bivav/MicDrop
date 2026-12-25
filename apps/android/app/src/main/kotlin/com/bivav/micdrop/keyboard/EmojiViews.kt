package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.text.TextUtils
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.isVisible
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.bivav.micdrop.R
import com.bivav.micdrop.core.EmojiCategory
import com.bivav.micdrop.core.EmojiSearch
import com.bivav.micdrop.core.EmojiTone
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import kotlin.math.abs
import kotlin.math.hypot
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val MATCH = ViewGroup.LayoutParams.MATCH_PARENT

/** One emoji. Empty ones fill up the last column of a category. */
@SuppressLint("ViewConstructor")
private class EmojiCell(look: Look) : View(look.context) {
    private val largest = look.px(Design.Size.emojiText * 0.9f) // Android's emoji fill more of their box
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = largest
        textAlign = Paint.Align.CENTER
    }
    private val pressedFill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = look.color(Design.Color.keyPressed) }
    private val corner = look.px(8f)
    var fillColor = 0
        set(value) {
            field = value
            invalidate()
        }
    var emoji = ""
        set(value) {
            field = value
            contentDescription = value
            isEnabled = value.isNotEmpty()
            importantForAccessibility = if (value.isEmpty()) IMPORTANT_FOR_ACCESSIBILITY_NO else IMPORTANT_FOR_ACCESSIBILITY_YES
            invalidate()
        }

    override fun getAccessibilityClassName(): CharSequence = android.widget.Button::class.java.name

    override fun setPressed(pressed: Boolean) {
        super.setPressed(pressed)
        fillColor = if (pressed && isEnabled) pressedFill.color else 0
    }

    /** Smaller where the rows are low, with the phone on its side. */
    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        paint.textSize = minOf(largest, h * 0.72f)
    }

    override fun onDraw(canvas: Canvas) {
        if (fillColor != 0) {
            pressedFill.color = fillColor
            canvas.drawRoundRect(0f, 0f, width.toFloat(), height.toFloat(), corner, corner, pressedFill)
        }
        if (emoji.isNotEmpty()) canvas.drawText(emoji, width / 2f, height / 2f - (paint.ascent() + paint.descent()) / 2, paint)
    }
}

private class EmojiAdapter(private val look: Look, private val cellWidth: () -> Int, private val pick: (place: Int) -> Unit) :
    RecyclerView.Adapter<EmojiAdapter.Holder>() {
    class Holder(val cell: EmojiCell) : RecyclerView.ViewHolder(cell)

    var emoji: List<String> = emptyList()

    override fun getItemCount() = emoji.size

    override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): Holder {
        val holder = Holder(EmojiCell(look).apply { layoutParams = RecyclerView.LayoutParams(cellWidth(), MATCH) })
        holder.cell.setOnClickListener { holder.bindingAdapterPosition.takeIf { it >= 0 }?.let(pick) }
        return holder
    }

    override fun onBindViewHolder(holder: Holder, position: Int) {
        holder.cell.layoutParams.width = cellWidth()
        holder.cell.emoji = emoji[position]
    }
}

/**
 * Stands in for the keys; the strip and its mic stay.
 *
 * ```
 *  Smileys & People
 *  😀 😁 😂 …  four rows, scrolling sideways through recents and every category
 *  ABC  🔍 📋 🕘 ☺ 🐾 🍴 ⚽ 🚗 💡 ♥ ⚑  ⌫
 * ```
 * Holding an emoji that has skin tones offers them, and remembers the choice. Exists only while open.
 */
@SuppressLint("ViewConstructor")
class EmojiPanelView(private val look: Look, private val controller: KeyboardController, private val feedback: Feedback, isKnown: (String) -> Boolean) :
    ViewGroup(look.context) {
    private class Section(val title: String, val icon: Int, val emoji: List<String>, val isRecent: Boolean = false) {
        /** Its first place in the grid. */
        var start = 0
    }

    private val rows = Design.Size.emojiRows.toInt()

    /** Fixed while open: recent ones would otherwise move about under the finger. */
    private val sections: List<Section> = buildList {
        val recents = controller.emojiHistory.recents.filter(isKnown)
        if (recents.isNotEmpty()) add(Section(Strings.Emoji.recent, R.drawable.ic_recent, recents, isRecent = true))
        for (category in EmojiCategory.entries) add(Section(category.title, icon(category), category.emoji.filter(isKnown)))
    }

    /** As they are without a tone, with empty ones so that every category starts a column. */
    private val places: List<String> = buildList {
        for (section in sections) {
            section.start = size
            addAll(section.emoji)
            while (size % rows != 0) add("")
        }
    }
    private val title = TextView(context).apply {
        setTextDp(Design.Size.emojiTitleText)
        typeface = Look.semibold
        setTextColor(look.color(Design.Color.secondaryText))
        gravity = Gravity.CENTER_VERTICAL
        ViewCompat.setAccessibilityHeading(this, true)
    }
    private val adapter = EmojiAdapter(look, ::cellWidth, ::pick)
    private val grid = RecyclerView(context).apply {
        layoutManager = GridLayoutManager(context, rows, RecyclerView.HORIZONTAL, false)
        itemAnimator = null
        setHasFixedSize(true)
        addItemDecoration(object : RecyclerView.ItemDecoration() {
            override fun getItemOffsets(out: Rect, view: View, parent: RecyclerView, state: RecyclerView.State) {
                val place = parent.getChildAdapterPosition(view)
                val section = sectionAt(place)
                if (section.start > 0 && place < section.start + rows) out.left = look.round(14f)
            }
        })
        setPadding(look.round(Design.Size.emojiInset), 0, look.round(Design.Size.emojiInset), 0)
        clipToPadding = false
        addOnScrollListener(object : RecyclerView.OnScrollListener() {
            override fun onScrolled(view: RecyclerView, dx: Int, dy: Int) = showSection()
        })
    }
    private val letters = TextButton(context) {
        feedback.key()
        controller.hideEmoji()
    }.apply {
        text = LETTERS
        contentDescription = Strings.Key.letters
        setTextDp(Design.Size.keySpecialText)
        typeface = Look.medium
        setTextColor(look.color(Design.Color.text))
    }
    private val search = barButton(R.drawable.ic_search, Strings.Emoji.search) { controller.searchEmoji() }
    private val clipboard = barButton(R.drawable.ic_clipboard, Strings.Clipboard.title) { controller.clips.show() }
    private val categories = sections.map { section ->
        barButton(section.icon, section.title) {
            dismissTones()
            (grid.layoutManager as GridLayoutManager).scrollToPositionWithOffset(section.start, 0)
            select(section)
        }
    }
    private val delete = PressButton(
        context,
        press = {
            feedback.key()
            controller.typing.startDeleting()
        },
        release = controller.typing::stopDeleting,
    ).apply {
        setImageDrawable(look.icon(R.drawable.ic_delete, look.color(Design.Color.text)))
        contentDescription = Strings.Key.delete
        val margin = look.round(12f)
        setPadding(margin, margin, margin, margin)
    }
    private var selected: Section? = null
    private var tones: TonePicker? = null

    init {
        setBackgroundColor(look.color(Design.Color.panel))
        adapter.emoji = shown()
        grid.adapter = adapter
        for (view in listOf(title, grid, letters, search, clipboard) + categories + delete) addView(view)
        select(sections.first())
        refresh()
    }

    /** No clipboard in password boxes. While a copied text is edited, the emoji go into it, and there is no other place to go. */
    fun refresh() {
        val isEditing = controller.state.draft.value != null
        search.isShown(!isEditing)
        clipboard.isShown(!isEditing && !controller.state.status.value.isPassword)
        requestLayout()
    }

    /** In the tone last picked. Recent ones exactly as they were typed. */
    private fun shown() = places.mapIndexed { i, emoji -> if (sectionAt(i).isRecent) emoji else controller.emojiHistory.preferred(emoji) }

    private fun barButton(icon: Int, name: String, tap: () -> Unit) = PressButton(context, tap = {
        feedback.key()
        tap()
    }).apply {
        setImageDrawable(look.icon(icon, look.color(Design.Color.text)))
        contentDescription = name
        val margin = look.round((Design.Size.emojiBar - Design.Size.emojiBarSymbol - 5) / 2)
        setPadding(0, margin, 0, margin)
    }

    private fun icon(category: EmojiCategory) = when (category) {
        EmojiCategory.PEOPLE -> R.drawable.ic_emoji
        EmojiCategory.NATURE -> R.drawable.ic_nature
        EmojiCategory.FOOD -> R.drawable.ic_food
        EmojiCategory.ACTIVITY -> R.drawable.ic_activity
        EmojiCategory.TRAVEL -> R.drawable.ic_travel
        EmojiCategory.OBJECTS -> R.drawable.ic_objects
        EmojiCategory.SYMBOLS -> R.drawable.ic_symbols
        EmojiCategory.FLAGS -> R.drawable.ic_flags
    }

    private fun sectionAt(place: Int) = sections.last { it.start <= maxOf(0, place) }

    // Layout

    /** Part of a column shows at the edge, as a hint that it scrolls. */
    private fun cellWidth() = ((width - look.px(Design.Size.emojiInset)) / Design.Size.emojiColumns).toInt()

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) =
        setMeasuredDimension(MeasureSpec.getSize(widthMeasureSpec), MeasureSpec.getSize(heightMeasureSpec))

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val w = r - l
        val h = b - t
        val top = look.round(Design.Size.emojiTitle)
        val bar = h - look.round(Design.Size.emojiBar)
        place(title, look.round(14f), 0, w - look.round(14f), top)
        place(grid, 0, top, w, bar)
        // ABC stands where the 123 key was.
        val side = (w / 10f * 1.25f).toInt()
        place(letters, 0, bar, side, h)
        place(delete, w - side, bar, w, h)
        val buttons = (listOf(search, clipboard) + categories).filter { it.isVisible }
        val slot = (w - 2f * side) / buttons.size
        for ((i, button) in buttons.withIndex()) place(button, (side + i * slot).toInt(), bar, (side + (i + 1) * slot).toInt(), h)
        tones?.let { place(it, 0, 0, w, h) }
        if (changed) grid.post { adapter.notifyDataSetChangedAfterResize() }
    }

    @SuppressLint("NotifyDataSetChanged") // the size of every cell changed
    private fun EmojiAdapter.notifyDataSetChangedAfterResize() = notifyDataSetChanged()

    private fun place(view: View, l: Int, t: Int, r: Int, b: Int) {
        view.measure(MeasureSpec.makeMeasureSpec(r - l, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(b - t, MeasureSpec.EXACTLY))
        view.layout(l, t, r, b)
    }

    /** The category under the left part of the grid. */
    private fun showSection() {
        val cell = grid.findChildViewUnder(cellWidth() * 1f, grid.height / rows / 2f) ?: return
        select(sectionAt(grid.getChildAdapterPosition(cell)))
    }

    private fun select(section: Section) {
        if (section === selected) return
        selected = section
        title.text = section.title
        for ((i, button) in categories.withIndex()) {
            val isSelected = sections[i] === section
            button.isSelected = isSelected
            button.imageTintList = android.content.res.ColorStateList.valueOf(
                if (isSelected) look.color(Design.Color.text) else look.color(Design.Color.secondaryText, 0.7f),
            )
        }
    }

    private fun pick(place: Int) {
        if (places[place].isEmpty()) return
        feedback.key()
        controller.typeEmoji(adapter.emoji[place])
    }

    // Skin tones

    private var downX = 0f
    private var downY = 0f
    private val slop = ViewConfiguration.get(context).scaledTouchSlop
    private val holding = Runnable { offerTones() }

    /** The finger that opened the tones is still down: it can slide to one. */
    private var isSliding = false

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = event.x
                downY = event.y
                if (tones == null) postDelayed(holding, Design.Time.emojiHold)
            }
            MotionEvent.ACTION_MOVE -> if (hypot(event.x - downX, event.y - downY) > slop) removeCallbacks(holding)
            else -> removeCallbacks(holding)
        }
        if (!isSliding) return super.dispatchTouchEvent(event)
        when (event.actionMasked) {
            MotionEvent.ACTION_MOVE -> tones?.track(event.x, event.y)
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                isSliding = false
                // Lifted without sliding to one: they stay open for a tap.
                if (event.actionMasked == MotionEvent.ACTION_UP) tones?.finish()
            }
        }
        return true
    }

    private fun offerTones() {
        val cell = grid.findChildViewUnder(downX - grid.left, downY - grid.top) as? EmojiCell ?: return
        val place = grid.getChildAdapterPosition(cell)
        val base = places.getOrNull(place) ?: return
        if (sectionAt(place).isRecent || !EmojiTone.isSupported(base)) return
        feedback.button()
        val now = android.os.SystemClock.uptimeMillis()
        val cancel = MotionEvent.obtain(now, now, MotionEvent.ACTION_CANCEL, downX, downY, 0)
        super.dispatchTouchEvent(cancel) // the finger no longer presses the emoji
        cancel.recycle()
        isSliding = true
        val options = listOf<EmojiTone?>(null) + EmojiTone.entries
        val bounds = Rect(cell.left + grid.left, cell.top + grid.top, cell.right + grid.left, cell.bottom + grid.top)
        val picker = TonePicker(look, options.map { it?.apply(base) ?: base }, bounds, close = ::dismissTones) { i ->
            dismissTones()
            feedback.key()
            controller.typeEmoji(base, options[i])
            adapter.emoji = shown()
            adapter.notifyItemChanged(place)
        }
        tones = picker
        addView(picker)
    }

    private fun dismissTones() {
        tones?.let(::removeView)
        tones = null
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        removeCallbacks(holding)
        delete.isPressed = false
        controller.typing.stopDeleting()
    }

    private companion object {
        const val LETTERS = "ABC"
    }
}

/** The six tones of one emoji in a bubble beside it. Covers the panel, so that a tap anywhere else closes it. */
@SuppressLint("ViewConstructor")
private class TonePicker(private val look: Look, options: List<String>, private val beside: Rect, close: () -> Unit, private val pick: (Int) -> Unit) :
    FrameLayout(look.context) {
    private val cells = options.mapIndexed { i, option ->
        EmojiCell(look).apply {
            emoji = option
            setOnClickListener { pick(i) }
        }
    }
    private val bubble = LinearLayout(context).apply {
        val margin = look.round(4f)
        setPadding(margin, margin, margin, margin)
        background = android.graphics.drawable.GradientDrawable().apply {
            cornerRadius = look.px(12f)
            setColor(look.color(Design.Color.popup))
        }
        elevation = look.px(8f)
        for (cell in cells) addView(cell, LinearLayout.LayoutParams(look.round(46f), look.round(48f)))
    }
    private var under: Int? = null

    init {
        setOnClickListener { close() }
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        addView(bubble, LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT))
    }

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        val margin = look.round(4f)
        val w = bubble.measuredWidth
        val h = bubble.measuredHeight
        val x = (beside.centerX() - w / 2).coerceIn(margin, maxOf(margin, width - w - margin))
        // Above the emoji, or below it where there is no room.
        val above = beside.top - h - margin / 2
        val y = if (above >= 0) above else beside.bottom + margin / 2
        bubble.layout(x, y, x + w, y + h)
    }

    /** Forgiving above and below, since the finger hides the bubble. */
    fun track(x: Float, y: Float) {
        val inside = x - bubble.left
        val isNear = abs(y - (bubble.top + bubble.bottom) / 2f) < bubble.height / 2f + look.px(14f)
        under = cells.indexOfFirst { isNear && inside >= it.left && inside < it.right }.takeIf { it >= 0 }
        for ((i, cell) in cells.withIndex()) cell.fillColor = if (i == under) look.color(Design.Color.secondaryText, 0.35f) else 0
    }

    fun finish() {
        under?.let(pick)
    }
}

/**
 * Emoji search: the query in place of the strip, and a row of results below it. The letters below type
 * the query. Exists only while open.
 */
@SuppressLint("ViewConstructor")
class EmojiSearchView(
    private val look: Look,
    private val controller: KeyboardController,
    private val feedback: Feedback,
    private val isKnown: (String) -> Boolean,
) : LinearLayout(look.context) {
    private var scope: CoroutineScope? = null

    /** Null for the moment it takes to build. */
    private var search: EmojiSearch? = null
    private val adapter = EmojiAdapter(look, { ((width - look.px(Design.Size.emojiInset)) / Design.Size.emojiColumns).toInt() }) { place ->
        feedback.key()
        controller.typeEmoji(results[place])
    }
    private var results: List<String> = emptyList()
    private val query = TextView(context).apply {
        setTextDp(Design.Size.suggestionText)
        maxLines = 1
        ellipsize = TextUtils.TruncateAt.START // the end is where the typing happens
        gravity = Gravity.CENTER_VERTICAL
        background = look.pill(look.color(Design.Color.key))
        compoundDrawablePadding = look.round(6f)
        setPadding(look.round(12f), 0, look.round(12f), 0)
        val size = look.round(18f)
        setCompoundDrawables(look.icon(R.drawable.ic_search, look.color(Design.Color.secondaryText)).apply { setBounds(0, 0, size, size) }, null, null, null)
        contentDescription = Strings.Emoji.search
        accessibilityLiveRegion = ACCESSIBILITY_LIVE_REGION_POLITE
    }
    private val close = PressButton(context, tap = {
        feedback.key()
        controller.closeEmojiSearch()
    }).apply {
        setImageDrawable(look.icon(R.drawable.ic_close, look.color(Design.Color.secondaryText)))
        contentDescription = Strings.Emoji.closeSearch
        val margin = look.round(13f)
        setPadding(margin, margin, margin, margin)
    }
    private val row = RecyclerView(context).apply {
        layoutManager = LinearLayoutManager(context, RecyclerView.HORIZONTAL, false)
        itemAnimator = null
        setPadding(look.round(Design.Size.emojiInset), 0, look.round(Design.Size.emojiInset), 0)
        clipToPadding = false
    }
    private val none = TextView(context).apply {
        text = Strings.Emoji.none
        setTextDp(15f)
        setTextColor(look.color(Design.Color.secondaryText))
        gravity = Gravity.CENTER
    }

    init {
        orientation = VERTICAL
        setBackgroundColor(look.color(Design.Color.panel))
        row.adapter = adapter
        val top = LinearLayout(context).apply {
            gravity = Gravity.CENTER_VERTICAL
            addView(query, LayoutParams(0, look.round(Design.Size.strip - 9), 1f).apply { marginStart = look.round(8f) })
            addView(close, LayoutParams(look.round(48f), MATCH))
        }
        addView(top, LayoutParams(MATCH, 0, Design.Size.strip))
        val below = FrameLayout(context).apply {
            addView(row, FrameLayout.LayoutParams(MATCH, MATCH))
            addView(none, FrameLayout.LayoutParams(MATCH, MATCH))
        }
        addView(below, LayoutParams(MATCH, 0, Design.Size.keyRow))
        refresh()
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        scope = MainScope().apply {
            launch {
                search = withContext(Dispatchers.Default) { EmojiSearch(isKnown) }
                refresh()
            }
        }
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        scope?.cancel()
        scope = null
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        post { show(results) }
    }

    @SuppressLint("SetTextI18n") // the bar stands for the cursor
    fun refresh() {
        val typed = controller.state.emojiQuery.value
        query.text = if (typed.isEmpty()) "|${Strings.Emoji.search}" else "$typed|"
        query.setTextColor(look.color(if (typed.isEmpty()) Design.Color.secondaryText else Design.Color.text))
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.R) query.stateDescription = typed
        val history = controller.emojiHistory
        show(
            when {
                // Recent ones exactly as they were typed.
                typed.isEmpty() && history.recents.isNotEmpty() -> EmojiSearch.suggestions(history.recents, isKnown)
                typed.isEmpty() -> EmojiSearch.suggestions(emptyList(), isKnown).map(history::preferred)
                else -> (search ?: return).results(typed, history.recents).map(history::preferred)
            },
        )
    }

    @SuppressLint("NotifyDataSetChanged") // another query, other results
    private fun show(found: List<String>) {
        none.isShown(found.isEmpty())
        results = found
        adapter.emoji = found
        adapter.notifyDataSetChanged()
        row.scrollToPosition(0)
    }
}
