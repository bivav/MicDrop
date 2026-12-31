package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PointF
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
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.graphics.withTranslation
import androidx.core.view.ViewCompat
import androidx.core.view.doOnPreDraw
import androidx.core.view.drawToBitmap
import androidx.recyclerview.widget.DiffUtil
import androidx.recyclerview.widget.RecyclerView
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

    /** How big the star is. It grows when it comes while the card is on the screen. */
    private var starSize = 1f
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

    /** Whose card it is. */
    var shownId: String? = null
        private set

    fun show(clip: Clip) {
        shownId = clip.id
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

    fun starComes() = android.animation.ValueAnimator.ofFloat(0f, 1f).apply {
        val spring = Spring(0.4, 0.3)
        duration = spring.milliseconds
        interpolator = spring
        addUpdateListener {
            starSize = it.animatedValue as Float
            invalidate()
        }
    }.start()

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
        canvas.withTranslation(width - side - star.bounds.width().toFloat(), above.toFloat()) {
            scale(starSize, starSize, star.bounds.exactCenterX(), star.bounds.exactCenterY())
            star.draw(this)
        }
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
 * Until copies are kept, it says what that does, with a button that turns it on. Exists only while open. It moves as the iPhone's
 * `ClipPanelView` does. [bin] is in the strip above.
 */
@SuppressLint("ViewConstructor")
class ClipboardPanelView(
    private val look: Look, private val controller: KeyboardController, private val feedback: Feedback, private val bin: View,
) : FrameLayout(look.context) {
    private sealed interface Row {
        data class Item(val clip: Clip) : Row

        /** [isAlone]: it has the whole panel. */
        data class Offer(val isAlone: Boolean) : Row
        data object Empty : Row
    }

    private val clips get() = controller.clips
    private var rows: List<Row> = emptyList()
    private val adapter = Adapter()
    private val gap = look.round(Design.Size.clipCardGap)

    /** Never shown: it tells how high a card is. */
    private val measuring = ClipCell(look, feedback, tap = {}, hold = {}).apply { layoutParams = LayoutParams(MATCH, WRAP) }
    private val layout = ClipLayoutManager(ClipColumns(look.round(Design.Size.stripPadding), gap, look.round(UNEVEN))) { rows.map(::entry) }
    private val list = RecyclerView(context).apply {
        layoutManager = layout
        itemAnimator = null // `refresh` moves the cards
        isVerticalFadingEdgeEnabled = true
        setFadingEdgeLength(look.round(12f))
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
    }

    /** The menu of an item, or the question. Covers the panel, so that a tap anywhere else closes it. */
    private var cover: Cover? = null
    private var hasShownCards = false

    /** Its field is on the way back to it, so its card isn't there yet. */
    private var hidden: String? = null

    /** The cards are on their way into the bin. */
    private var isClearing = false

    init {
        setBackgroundColor(look.color(Design.Color.panel))
        clipChildren = false // what flies into the bin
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
        val moves = hasShownCards && isAttachedToWindow && Look.moves
        val stood = if (moves) cells().associate { (id, cell) -> id to PointF(cell.x, cell.y) } else emptyMap()
        if (moves) {
            val left = now.mapNotNullTo(HashSet()) { (it as? Row.Item)?.clip?.id }
            for ((id, cell) in cells()) if (id !in left) sayGoodbye(cell)
        }
        isClearing = false
        rows = now
        DiffUtil.calculateDiff(object : DiffUtil.Callback() {
            override fun getOldListSize() = before.size
            override fun getNewListSize() = now.size
            override fun areItemsTheSame(old: Int, new: Int): Boolean {
                val (a, b) = before[old] to now[new]
                return if (a is Row.Item && b is Row.Item) a.clip.id == b.clip.id else a == b
            }
            override fun areContentsTheSame(old: Int, new: Int) = before[old] == now[new]
        }).dispatchUpdatesTo(adapter)
        if (moves) list.doOnPreDraw { glide(before, stood) } else if (!hasShownCards && now.any { it is Row.Item }) list.doOnPreDraw { arrive() }
    }

    private fun clips(rows: List<Row>) = rows.mapNotNull { (it as? Row.Item)?.clip }.associateBy { it.id }

    /** Every card goes to its new place from where it [stood], and the one that was changed goes over the others. */
    private fun glide(before: List<Row>, stood: Map<String, PointF>) {
        val (old, new) = clips(before) to clips(rows)
        if (Row.Empty in rows && Row.Empty !in before) list.getChildAt(0)?.apply {
            alpha = 0f
            scaleX = 0.9f
            scaleY = 0.9f
            animate().alpha(1f).scaleX(1f).scaleY(1f).with(Spring(0.45, 0.2)).setStartDelay(200)
        }
        for ((id, cell) in cells()) {
            val from = stood[id]
            if (from != null) {
                val changed = old[id]?.isFavourite != new[id]?.isFavourite
                if (changed && new[id]?.isFavourite == true) cell.starComes()
                if (from.x == cell.left.toFloat() && from.y == cell.top.toFloat()) continue
                cell.translationZ = if (changed) 1f else 0f
                cell.translationX = from.x - cell.left
                cell.translationY = from.y - cell.top
                cell.animate().translationX(0f).translationY(0f).with(GLIDE).withEndAction { cell.translationZ = 0f }
            } else if (id !in old) {
                cell.alpha = 0f
                cell.scaleX = 0.7f
                cell.scaleY = 0.7f
                cell.animate().alpha(1f).scaleX(1f).scaleY(1f).with(GLIDE)
            }
        }
    }

    /** The first cards come after the panel, one a little behind the other. */
    private fun arrive() {
        if (hasShownCards) return
        hasShownCards = true
        if (!Look.moves || !isAttachedToWindow) return
        for ((_, cell) in cells()) {
            val row = cell.top / look.px(50f) // those beside each other come together
            cell.translationX = look.px(40 + 30 * row)
            cell.animate().translationX(0f).with(ARRIVE).setStartDelay((35 * row).toLong())
        }
    }

    /** It shrinks away where it was, or flies into the bin. */
    private fun sayGoodbye(cell: ClipCell) {
        if (cell.width == 0 || cell.height == 0) return
        val place = Rect(0, 0, cell.width, cell.height).also { offsetDescendantRectToMyCoords(cell, it) }
        val card = ImageView(context).apply {
            setImageBitmap(cell.drawToBitmap())
            importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
            x = place.left.toFloat()
            y = place.top.toFloat()
        }
        addView(card, LayoutParams(place.width(), place.height()))
        val going = card.animate().alpha(0f).scaleX(0.15f).scaleY(0.15f).withEndAction { removeView(card) }
        if (isClearing) {
            val to = binPlace()
            going.x(to.exactCenterX() - place.width() / 2f).y(to.exactCenterY() - place.height() / 2f).with(FLY)
        } else {
            going.with(SHRINK)
        }
    }

    /** Above this panel. */
    private fun binPlace() = Rect(0, 0, bin.width, bin.height).also {
        (parent as ViewGroup).offsetDescendantRectToMyCoords(bin, it)
        it.offset(-left, -top)
    }

    private fun cells(): List<Pair<String, ClipCell>> = (0 until list.childCount).mapNotNull { i ->
        val cell = list.getChildAt(i) as? ClipCell ?: return@mapNotNull null
        (cell.shownId ?: return@mapNotNull null) to cell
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
            return when (viewType) {
                ITEM -> {
                    lateinit var holder: Holder<ClipCell>
                    fun clip() = (rows.getOrNull(holder.bindingAdapterPosition) as? Row.Item)?.clip
                    val cell = ClipCell(look, feedback, tap = { clip()?.let(clips::type) }, hold = { clip()?.let { offer(it, holder.shown) } })
                    holder = Holder(cell)
                    holder
                }
                OFFER -> Holder(offerToKeep())
                else -> Holder(nothing(Strings.Clipboard.emptyTitle, Strings.Clipboard.empty))
            }
        }

        override fun onBindViewHolder(holder: Holder<*>, position: Int) {
            val clip = (rows[position] as? Row.Item)?.clip ?: return
            (holder.shown as ClipCell).show(clip)
            holder.shown.alpha = if (clip.id == hidden) 0f else 1f
        }

        /** The next card in it is still. */
        override fun onViewRecycled(holder: Holder<*>) = with(holder.shown) {
            animate().cancel()
            animate().startDelay = 0
            translationX = 0f
            translationY = 0f
            translationZ = 0f
            scaleX = 1f
            scaleY = 1f
        }
    }

    private fun entry(row: Row): ClipColumns.Entry {
        fun high(view: View, width: Int): Int {
            view.measure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED))
            return view.measuredHeight
        }
        return when (row) {
            is Row.Item -> ClipColumns.Entry(row.clip.id) { width -> heights.getOrPut(row.clip to width) { high(measuring.apply { show(row.clip) }, width) } }
            is Row.Offer -> ClipColumns.Entry(null) { width -> if (row.isAlone) list.height - gap else high(offerToKeep().apply { layoutParams = LayoutParams(MATCH, WRAP) }, width) }
            Row.Empty -> ClipColumns.Entry(null) { list.height - gap }
        }
    }

    private val heights = HashMap<Pair<Clip, Int>, Int>()

    // The card that becomes the field, and the field that becomes its card

    /** What the card of [id] looks like, and where it is in the keyboard. */
    fun seen(id: String): Seen? {
        val cell = cells().firstOrNull { it.first == id }?.second ?: return null
        if (cell.width == 0 || cell.height == 0) return null
        val place = Rect(0, 0, cell.width, cell.height).also { (parent as ViewGroup).offsetDescendantRectToMyCoords(cell, it) }
        return Seen(cell.drawToBitmap(), place)
    }

    /** The card of [id] is in view, but it isn't there until [show]. */
    fun waitFor(id: String) {
        val at = rows.indexOfFirst { (it as? Row.Item)?.clip?.id == id }
        if (at < 0) return
        hidden = id
        layout.wanted = at
    }

    fun show() {
        hidden = null
        for ((_, cell) in cells()) cell.alpha = 1f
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
        val red = Look.red(look.isDark)
        val menu = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            choice(if (clip.isFavourite) LineIcon.STAR_OFF else LineIcon.STAR,
                if (clip.isFavourite) Strings.Clipboard.unfavourite else Strings.Clipboard.favourite) { clips.setFavourite(clip, !clip.isFavourite) }
            choice(LineIcon.PENCIL, Strings.Clipboard.edit) { clips.edit(clip) }
            choice(LineIcon.TRASH_2, Strings.Clipboard.delete, red) { clips.delete(clip) }
        }
        cover(menu, beside)
    }

    private fun LinearLayout.choice(icon: LineIcon, name: String, color: Int = look.color(Design.Color.text), act: () -> Unit) {
        val button = TextButton(context) {
            feedback.key()
            uncover(act) // the card changes once the menu is back in it
        }.apply {
            text = name
            setTextDp(Design.Size.suggestionText - 2)
            setTextColor(color)
            gravity = Gravity.CENTER_VERTICAL or Gravity.START
            setCompoundDrawables(look.icon(icon, color), null, null, null)
            compoundDrawablePadding = look.round(12f)
            setPadding(look.round(14f), 0, look.round(18f), 0)
        }
        addView(button, LinearLayout.LayoutParams(MATCH, look.round(Design.Size.touchTarget)))
    }

    /** The bin asks first, in a menu that grows out of it. While a menu is open, it only closes that, as a tap anywhere else does. */
    fun ask() {
        if (cover != null) return uncover {}
        val menu = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            addView(note(Strings.Clipboard.clearQuestion).apply {
                setTextDp(Design.Size.clipCardSmall)
                gravity = Gravity.START
                setPadding(look.round(14f), look.round(12f), look.round(18f), look.round(4f))
            }, LinearLayout.LayoutParams(MATCH, WRAP))
            choice(LineIcon.TRASH_2, Strings.Clipboard.clear, Look.red(look.isDark)) {
                isClearing = true
                clips.clear()
            }
        }
        cover(menu, binPlace())
    }

    /** [out]: what the menu is about, and grows out of. */
    private fun cover(menu: View, out: Rect) {
        cover?.let(::removeView)
        cover = Cover(look, menu, out) { uncover {} }.also {
            addView(it, LayoutParams(MATCH, MATCH))
            it.grow()
        }
    }

    private fun uncover(then: () -> Unit) {
        val open = cover ?: return
        cover = null
        open.shrink {
            removeView(open)
            then()
        }
    }

    /** For pictures. */
    fun holdItem(place: Int) {
        val at = rows.indices.filter { rows[it] is Row.Item }[place]
        list.findViewHolderForAdapterPosition(at)?.let { offer((rows[at] as Row.Item).clip, it.itemView) }
    }

    private companion object {
        /** From here on the shorter column takes a card that was in the other one. */
        const val UNEVEN = 110f
        val GLIDE = Spring(0.45, 0.14)
        val ARRIVE = Spring(0.55, 0.18)
        val SHRINK = Spring(0.32, 0.0)
        val FLY = Spring(0.45, 0.0)
        const val ITEM = 1
        const val OFFER = 2
        const val EMPTY = 3
    }
}

/**
 * A menu over the panel, which grows out of what it is about ([beside]) and goes back into it: below, above or at its side.
 * A tap outside it closes it.
 */
@SuppressLint("ViewConstructor")
class Cover(private val look: Look, private val bubble: View, private val beside: Rect, close: () -> Unit) : FrameLayout(look.context) {
    private var isClosing = false

    init {
        setOnClickListener { close() }
        contentDescription = Strings.Clipboard.cancel
        bubble.background = Glass(look, height = 0f)
        clipChildren = false
        bubble.isClickable = true // a tap between its buttons doesn't close it
        addView(bubble, LayoutParams(WRAP, WRAP))
    }

    fun grow() {
        if (!Look.moves) return
        bubble.alpha = 0f
        bubble.scaleX = 0.3f
        bubble.scaleY = 0.3f
        bubble.animate().alpha(1f).scaleX(1f).scaleY(1f).with(Spring(0.32, 0.2))
    }

    fun shrink(done: () -> Unit) {
        isClosing = true
        if (!Look.moves || !isAttachedToWindow) return done()
        bubble.animate().alpha(0f).scaleX(0.3f).scaleY(0.3f).setDuration(150).setInterpolator(android.view.animation.DecelerateInterpolator()).withEndAction(done)
    }

    override fun dispatchTouchEvent(event: MotionEvent) = !isClosing && super.dispatchTouchEvent(event)

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        val margin = look.round(4f)
        val w = bubble.measuredWidth
        val h = bubble.measuredHeight
        fun within(at: Int, size: Int, room: Int) = at.coerceIn(margin, maxOf(margin, room - size - margin))
        val below = beside.bottom + margin
        val above = beside.top - margin - h
        val fits = below + h <= height - margin || above >= margin
        val x = within(when {
            fits -> beside.centerX() - w / 2
            beside.centerX() < width / 2 -> beside.right + margin
            else -> beside.left - margin - w
        }, w, width)
        val y = within(if (!fits) beside.centerY() - h / 2 else if (above >= margin && below + h > height - margin) above else below, h, height)
        bubble.pivotX = beside.exactCenterX() - x
        bubble.pivotY = beside.exactCenterY() - y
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

    /** Of the text that is edited. */
    val id = controller.state.draft.value?.id.orEmpty()

    /** What the field looks like, and where it is in the keyboard. */
    fun seen(): Seen? {
        if (scroll.width == 0 || scroll.height == 0) return null
        val place = Rect(0, 0, scroll.width, scroll.height).also { (parent as ViewGroup).offsetDescendantRectToMyCoords(scroll, it) }
        return Seen(scroll.drawToBitmap(), place)
    }

    /** Whether the field is there, or still on its way from the card. */
    fun hasField(isThere: Boolean) {
        scroll.alpha = if (isThere) 1f else 0f
    }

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
        if (text.toString() != draft.text) text = draft.text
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
