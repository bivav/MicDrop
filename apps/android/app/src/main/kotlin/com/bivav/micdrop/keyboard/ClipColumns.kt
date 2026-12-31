package com.bivav.micdrop.keyboard

import android.graphics.Rect
import androidx.recyclerview.widget.RecyclerView
import kotlin.math.abs

/**
 * Where the cards of the clipboard are: two columns, each card as high as its text. The next one goes where there is more room, and
 * stays in its column as long as the panel is open, so that few of them move when one comes or goes. The same as `ClipLayout` on the
 * iPhone. Knows nothing of Android's views, so its tests run on a computer.
 */
class ClipColumns(private val side: Int, private val gap: Int, private val uneven: Int) {
    class Place(val left: Int, val top: Int, val right: Int, val bottom: Int)

    /** [id] is null for a notice, which is as wide as both columns. */
    class Entry(val id: String?, val height: (width: Int) -> Int)

    /** Those on the left. */
    private val isLeft = HashMap<String, Boolean>()
    var places: List<Place> = emptyList()
        private set

    /** Where the last one ends, with the room below it. */
    var end = 0
        private set

    fun put(entries: List<Entry>, width: Int) {
        val whole = width - 2 * side
        val column = (whole - gap) / 2
        val ends = intArrayOf(gap / 2, gap / 2)
        places = entries.map { (id, height) ->
            if (id == null) {
                val top = ends.max()
                val bottom = top + height(whole)
                ends.fill(bottom + gap)
                return@map Place(side, top, side + whole, bottom)
            }
            val isLeftShorter = ends[0] <= ends[1]
            val left = if (abs(ends[0] - ends[1]) > uneven) isLeftShorter else isLeft[id] ?: isLeftShorter
            isLeft[id] = left
            val x = if (left) side else side + whole - column
            val top = ends[if (left) 0 else 1]
            val bottom = top + height(column)
            ends[if (left) 0 else 1] = bottom + gap
            Place(x, top, x + column, bottom)
        }
        end = if (places.isEmpty()) 0 else ends.max()
    }

    private operator fun Entry.component1() = id
    private operator fun Entry.component2() = height
}

/** Shows what of [columns] is on the screen, and scrolls it. */
class ClipLayoutManager(private val columns: ClipColumns, private val entries: () -> List<ClipColumns.Entry>) : RecyclerView.LayoutManager() {
    private var offset = 0

    /** This one has to be in view the next time. */
    var wanted: Int? = null

    private val most get() = maxOf(0, columns.end - height)

    override fun generateDefaultLayoutParams() = RecyclerView.LayoutParams(RecyclerView.LayoutParams.WRAP_CONTENT, RecyclerView.LayoutParams.WRAP_CONTENT)
    override fun supportsPredictiveItemAnimations() = false // the panel moves them itself
    override fun canScrollVertically() = true
    override fun computeVerticalScrollOffset(state: RecyclerView.State) = offset
    override fun computeVerticalScrollExtent(state: RecyclerView.State) = height
    override fun computeVerticalScrollRange(state: RecyclerView.State) = maxOf(height, columns.end)

    override fun onLayoutChildren(recycler: RecyclerView.Recycler, state: RecyclerView.State) {
        detachAndScrapAttachedViews(recycler)
        columns.put(if (width == 0) emptyList() else entries(), width)
        wanted?.let(columns.places::getOrNull)?.let { place ->
            if (place.top < offset || place.bottom > offset + height) offset = (place.top + place.bottom - height) / 2
        }
        wanted = null
        offset = offset.coerceIn(0, most)
        if (state.itemCount == columns.places.size) fill(recycler)
    }

    private fun fill(recycler: RecyclerView.Recycler) {
        val seen = Rect(0, 0, width, height)
        for (i in childCount - 1 downTo 0) getChildAt(i)?.let { if (it.bottom <= seen.top || it.top >= seen.bottom) removeAndRecycleView(it, recycler) }
        val shown = (0 until childCount).mapNotNullTo(HashSet()) { getChildAt(it)?.let(::getPosition) }
        for ((position, place) in columns.places.withIndex()) {
            if (position in shown || place.bottom - offset <= seen.top || place.top - offset >= seen.bottom) continue
            val view = recycler.getViewForPosition(position)
            addView(view)
            view.measure(exactly(place.right - place.left), exactly(place.bottom - place.top))
            layoutDecorated(view, place.left, place.top - offset, place.right, place.bottom - offset)
        }
    }

    private fun exactly(size: Int) = android.view.View.MeasureSpec.makeMeasureSpec(size, android.view.View.MeasureSpec.EXACTLY)

    override fun scrollVerticallyBy(dy: Int, recycler: RecyclerView.Recycler, state: RecyclerView.State): Int {
        val by = (offset + dy).coerceIn(0, most) - offset
        offset += by
        offsetChildrenVertical(-by)
        fill(recycler)
        return by
    }

    override fun scrollToPosition(position: Int) {
        wanted = position
        requestLayout()
    }
}
