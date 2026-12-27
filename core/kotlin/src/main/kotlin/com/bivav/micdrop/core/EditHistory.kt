package com.bivav.micdrop.core

/**
 * What the keyboard changed right before the cursor, so that it can be undone and done again. For one text box, and only in
 * memory.
 */
public class EditHistory {
    public sealed interface Kind {
        /** Keys, emoji, suggestions and swiped words. One step for each word. */
        public data object Typing : Kind

        /** One step, up to the next key. */
        public data object Deleting : Kind

        /** One step for everything with the same name, such as a dictation that is typed while it is said. */
        public data class Whole(val name: String) : Kind
    }

    /** [inserted] went in where [removed] was, between [lead] and [tail]. */
    @ConsistentCopyVisibility
    public data class Step internal constructor(
        val removed: String,
        val inserted: String,
        val kind: Kind,
        internal val lead: String,
        internal val tail: String,
    )

    private val done = ArrayList<Step>()
    private val undone = ArrayList<Step>()

    public fun add(removed: String, inserted: String, lead: String, tail: String, kind: Kind) {
        if (removed == inserted) return
        undone.clear()
        val new = Step(removed, inserted, kind, lead.takeLast(AROUND), tail.take(AROUND))
        // Letters deleted inside the word that is still being typed: a correction, not a step
        if (kind == Kind.Typing && done.size > 1) {
            val typed = done[done.size - 2]
            val deleted = done.last()
            if (deleted.kind == Kind.Deleting && typed.kind == Kind.Typing && typed.inserted.length > deleted.removed.length) {
                val both = typed.followedBy(deleted)?.takeIf { it.goesOnWith(new) }?.followedBy(new)
                if (both != null) {
                    repeat(2) { done.removeAt(done.lastIndex) }
                    return keep(both)
                }
            }
        }
        val last = done.lastOrNull()
        if (last != null && last.kind == kind && (kind != Kind.Typing || last.goesOnWith(new))) {
            last.followedBy(new)?.let {
                done.removeAt(done.lastIndex)
                return keep(it)
            }
        }
        keep(new)
    }

    private fun keep(step: Step) {
        if (step.removed != step.inserted) done += step
        if (done.size > LIMIT) done.removeAt(0)
    }

    /** The step to undo: null when there is none, or when its text isn't right before the cursor any more. */
    public fun undoable(before: String, after: String): Step? = done.lastOrNull()?.takeIf { it.isThere(it.inserted, before, after) }

    public fun redoable(before: String, after: String): Step? = undone.lastOrNull()?.takeIf { it.isThere(it.removed, before, after) }

    public fun undo() {
        done.removeLastOrNull()?.let(undone::add)
    }

    public fun redo() {
        undone.removeLastOrNull()?.let(done::add)
    }

    /** [text] is right before the cursor, with around it what was there. An app may show less than there is. */
    private fun Step.isThere(text: String, before: String, after: String): Boolean {
        val whole = lead + text
        if (before.isEmpty() || whole.isEmpty()) { // some apps show nothing after a return
            return before.isEmpty() && (whole.isEmpty() || whole.last().isNewline() && removed.isEmpty()) && goOnAlike(tail, after)
        }
        return (before.endsWith(whole) || whole.endsWith(before) && before.characterCount >= TypingRules.minTruncatedMatch) &&
            goOnAlike(tail, after)
    }

    private fun goOnAlike(a: String, b: String): Boolean {
        val aEnds = a.all { it.isSpace() }
        val bEnds = b.all { it.isSpace() }
        return if (aEnds || bEnds) aEnds == bEnds else a.startsWith(b) || b.startsWith(a)
    }

    /** Still the same word: [next] doesn't begin another one after a space. */
    private fun Step.goesOnWith(next: Step): Boolean {
        val stays = if (inserted.endsWith(next.removed)) inserted.dropLast(next.removed.length) else ""
        val last = stays.lastOrNull() ?: return true
        val first = next.inserted.firstOrNull() ?: return true
        if (first.isSpace()) return next.inserted.all { it.isSpace() } // a swiped word brings its space
        return !last.isSpace()
    }

    /** Both as one step, or null when [next] was somewhere else. */
    private fun Step.followedBy(next: Step): Step? = when {
        !isThere(inserted, next.lead + next.removed, next.tail) -> null
        inserted.endsWith(next.removed) -> copy(inserted = inserted.dropLast(next.removed.length) + next.inserted)
        next.removed.endsWith(inserted) ->
            copy(removed = next.removed.dropLast(inserted.length) + removed, inserted = next.inserted, lead = next.lead)
        else -> null
    }

    private companion object {
        const val LIMIT = 200

        /** So much of what is around a step says where it was. */
        const val AROUND = 64
    }
}
