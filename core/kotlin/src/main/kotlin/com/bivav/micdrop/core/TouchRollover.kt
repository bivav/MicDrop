package com.bivav.micdrop.core

/**
 * Tracks the key under each finger and decides what each touch does.
 *
 * - Release keys (letters, space, return, pages) act when their touch lifts, on the key the finger is over then.
 * - When a new touch begins while a release key is still down, that key acts at once, oldest first, so typing fast with
 *   two thumbs never drops or swaps letters. Lifting that finger later does nothing.
 * - Hold keys (shift, backspace) act on press. Lifting them only ends the hold.
 * - A cancelled touch types nothing.
 */
public class TouchRollover<K> {
    public enum class Mode { COMMIT_ON_RELEASE, HOLD }

    public sealed interface Release<out K> {
        public data class Commit<K>(val key: K) : Release<K>
        public data class EndHold<K>(val key: K) : Release<K>

        /** An unknown, spent or cancelled touch. */
        public data object None : Release<Nothing>
    }

    private enum class State { PENDING, HELD, SPENT }

    private class Entry<K>(val touch: Int, var key: K, var state: State)

    /** Oldest first. */
    private val entries = ArrayList<Entry<K>>()

    /** Acts on every release key still down. Call it when a new touch begins, before working out what that one means. */
    public fun flush(): List<K> = entries.filter { it.state == State.PENDING }.map {
        it.state = State.SPENT
        it.key
    }

    /** Starts tracking [touch]. Returns the earlier release keys that act now. */
    public fun begin(touch: Int, key: K, mode: Mode): List<K> {
        val committed = flush()
        entries.removeAll { it.touch == touch }
        entries += Entry(touch, key, if (mode == Mode.HOLD) State.HELD else State.PENDING)
        return committed
    }

    /** The finger moved onto [key]. True when that changed what lifting it would type. */
    public fun move(touch: Int, key: K): Boolean {
        val entry = entries.find { it.touch == touch }
        if (entry == null || entry.state != State.PENDING || entry.key == key) return false
        entry.key = key
        return true
    }

    public fun end(touch: Int): Release<K> {
        val entry = remove(touch) ?: return Release.None
        return when (entry.state) {
            State.PENDING -> Release.Commit(entry.key)
            State.HELD -> Release.EndHold(entry.key)
            State.SPENT -> Release.None
        }
    }

    public fun cancel(touch: Int): Release<K> {
        val entry = remove(touch) ?: return Release.None
        return if (entry.state == State.HELD) Release.EndHold(entry.key) else Release.None
    }

    /** Ends the holds that match (backspace, when another key is pressed). Lifting those fingers later does nothing. */
    public fun endHolds(matches: (K) -> Boolean): List<K> = entries.filter { it.state == State.HELD && matches(it.key) }.map {
        it.state = State.SPENT
        it.key
    }

    /** Forgets every touch. Returns the hold keys whose hold must end. */
    public fun cancelAll(): List<K> {
        val held = entries.filter { it.state == State.HELD }.map { it.key }
        entries.clear()
        return held
    }

    public fun isHeld(touch: Int): Boolean = entries.any { it.touch == touch && it.state == State.HELD }

    public fun isPending(touch: Int): Boolean = entries.any { it.touch == touch && it.state == State.PENDING }

    /** Keys that should look pressed. */
    public val pressedKeys: List<K> get() = entries.filter { it.state != State.SPENT }.map { it.key }

    /** The newest release key still down, shown in the popup. */
    public val pendingKey: K? get() = entries.lastOrNull { it.state == State.PENDING }?.key

    private fun remove(touch: Int): Entry<K>? = entries.find { it.touch == touch }?.also { entries.remove(it) }
}
