package com.bivav.micdrop.wear

/** What the options dial has round its rim, clockwise from the top. See "Options" in `shared/features/wear.md`. */
enum class Option { RAW, LANGUAGE, UNDO, DELETE_WORD, SPACE, USE_KEYS }

/** Which option the bezel has picked on the dial. */
class Dial {
    var picked = Option.RAW
        private set

    /**
     * The bezel turned one step on ([by] 1) or back (-1). It stops at the last; back past the first, it is false: the dial is
     * left, for Mochi.
     */
    fun turn(by: Int): Boolean {
        val to = picked.ordinal + by
        if (to < 0) return false
        picked = Option.entries[to.coerceAtMost(Option.entries.size - 1)]
        return true
    }

    fun pick(option: Option) {
        picked = option
    }

    fun reset() {
        picked = Option.RAW
    }
}
