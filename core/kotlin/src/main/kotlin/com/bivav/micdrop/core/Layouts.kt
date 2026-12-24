package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Design

/** One key on the keyboard. */
public sealed interface Key {
    public data class Character(val text: String) : Key
    public data object Shift : Key
    public data object Backspace : Key

    /** Switches to a page (0 letters, 1 symbols, 2 more symbols). [label] is what the key shows. */
    public data class Page(val page: Int, val label: String) : Key
    public data object Globe : Key

    /** Opens the emoji panel. */
    public data object Emoji : Key
    public data object Space : Key
    public data object Period : Key
    public data object Return : Key

    /** Shift and backspace act on press and while held. Every other key acts when its touch lifts. */
    public val isHeld: Boolean get() = this == Shift || this == Backspace

    /** Width in tenths of the keyboard. Null shares what is left equally. */
    public val units: Float?
        get() = when (this) {
            is Character, Space -> null
            is Page -> Design.Layout.widths["page"]
            Shift -> Design.Layout.widths["shift"]
            Backspace -> Design.Layout.widths["backspace"]
            Globe -> Design.Layout.widths["globe"]
            Emoji -> Design.Layout.widths["emoji"]
            Period -> Design.Layout.widths["period"]
            Return -> Design.Layout.widths["return"]
        }
}

public data class Point(val x: Float, val y: Float)

public data class Rect(val left: Float, val top: Float, val width: Float, val height: Float) {
    public val right: Float get() = left + width
    public val bottom: Float get() = top + height
    public val centerX: Float get() = left + width / 2
    public val centerY: Float get() = top + height / 2

    public fun contains(p: Point): Boolean = p.x >= left && p.x < right && p.y >= top && p.y < bottom
}

/** The keyboard pages of `shared/design/layouts.json`, five rows each, so every page's keys are the same size. */
public object Layouts {
    private val names = listOf("letters", "symbols", "moreSymbols")
    private val pages = listOf(Design.Layout.letters, Design.Layout.symbols, Design.Layout.moreSymbols)
        .map { rows -> rows.map { row -> row.map(::key) } }

    public fun rows(page: Int): List<List<Key>> = pages.getOrElse(page) { pages[0] }

    /**
     * Where the keys of one page go in [width] by [height]: rows of equal height, gaps split evenly around each key.
     * The a–l row is moved in by half a key on each side. Emoji search leaves out the top row.
     */
    public fun frames(rows: List<List<Key>>, page: Int, width: Float, height: Float, hGap: Float, vGap: Float): List<Rect> {
        if (rows.isEmpty() || width <= 0) return emptyList()
        val unit = width / 10
        val rowHeight = height / rows.size
        val leftOut = rows(page).size - rows.size
        val insetRows = names.getOrNull(page)?.let { Design.Layout.insetRows[it] }.orEmpty()
        val frames = ArrayList<Rect>()
        rows.forEachIndexed { r, row ->
            val inset = if (r + leftOut in insetRows) unit / 2 else 0f
            val available = width - 2 * inset
            val fixed = row.sumOf { (it.units ?: 0f).toDouble() }.toFloat() * unit
            val flexible = row.count { it.units == null }
            val share = if (flexible > 0) maxOf(0f, available - fixed) / flexible else 0f
            var x = inset
            for (key in row) {
                val cell = key.units?.let { it * unit } ?: share
                frames += Rect(x + hGap / 2, r * rowHeight + vGap / 2, cell - hGap, rowHeight - vGap)
                x += cell
            }
        }
        return frames
    }

    private fun key(name: String): Key = when {
        name.startsWith("=") -> Key.Character(name.drop(1))
        name.startsWith("page:") -> name.split(":", limit = 3).let { Key.Page(names.indexOf(it[1]), it[2]) }
        else -> when (name) {
            "shift" -> Key.Shift
            "backspace" -> Key.Backspace
            "globe" -> Key.Globe
            "emoji" -> Key.Emoji
            "space" -> Key.Space
            "period" -> Key.Period
            "return" -> Key.Return
            else -> error("no such key: $name")
        }
    }
}
