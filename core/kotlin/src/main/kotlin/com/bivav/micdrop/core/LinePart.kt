package com.bivav.micdrop.core

/** One line of an icon in `shared/design/icons.json`, in a box of 24 by 24. [data] is an SVG path with nothing but M, L, C and Z. */
public class LinePart(
    public val data: String,
    /** Lucide fills it too: a hole in a key. */
    public val isDot: Boolean = false,
    /** How it looks while the icon is chosen. Null for all parts of one that can't be. */
    public val chosen: Chosen? = null,
) {
    /** [CUT] and [HOLE] are left out of what is filled: its line, or its inside. The line of a [RING] is drawn again. */
    public enum class Chosen { FILL, LINE, CUT, HOLE, RING }
}
