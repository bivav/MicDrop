package com.bivav.micdrop.core

import java.util.UUID
import kotlinx.serialization.Serializable

/** A text that was copied. */
@Serializable
public data class Clip(
    val id: String,
    val text: String,
    /** Milliseconds since 1970, like every time here. */
    val copiedAt: Long,
    /** Null when it isn't a favourite. */
    val favouriteSince: Long? = null,
    /** What the user calls it, such as "Home address". Only a favourite has one. */
    val name: String? = null,
) {
    public val isFavourite: Boolean get() = favouriteSince != null
}

/** What is kept of what was copied, by the rules in `shared/features/clipboard.md`. */
@Serializable
public data class ClipList(val clips: List<Clip> = emptyList()) {
    /** The newest favourite first. */
    public val favourites: List<Clip> get() = clips.filter { it.isFavourite }.sortedByDescending { it.favouriteSince }

    /** The last one copied first, without the favourites. */
    public val recent: List<Clip> get() = clips.filter { !it.isFavourite }.sortedByDescending { it.copiedAt }

    public fun adding(text: String, now: Long): ClipList = if (isWorthKeeping(text)) ClipList(clips.with(text, now)).pruned(now) else this

    /** The list may be too long after it. */
    private fun List<Clip>.with(text: String, now: Long) =
        if (any { it.text == text }) map { if (it.text == text) it.copy(copiedAt = now) else it }
        else this + Clip(UUID.randomUUID().toString(), text, copiedAt = now)

    /**
     * The same when the new text isn't worth keeping. Another one with that text goes, and passes on that it was a favourite, and
     * its name.
     */
    public fun editing(id: String, text: String): ClipList {
        val old = clips.find { it.id == id }
        if (old == null || !isWorthKeeping(text)) return this
        val other = clips.find { it.id != id && it.text == text }
        val new = old.copy(text = text, favouriteSince = old.favouriteSince ?: other?.favouriteSince, name = old.name ?: other?.name)
        return ClipList(clips.filter { it != other }.map { if (it.id == id) new else it })
    }

    /** One that no longer is a favourite counts as copied now, or its age could delete it at once. */
    public fun withFavourite(id: String, isFavourite: Boolean, now: Long): ClipList = ClipList(
        clips.map {
            when {
                it.id != id || it.isFavourite == isFavourite -> it
                isFavourite -> it.copy(favouriteSince = now)
                else -> it.copy(favouriteSince = null, copiedAt = now, name = null)
            }
        },
    ).pruned(now)

    /** One with a name is a favourite, so it stays. A name that another text had is taken from that one. An empty one takes it away. */
    public fun withName(id: String, name: String, now: Long): ClipList {
        val new = clean(name).ifEmpty { null }
        if (clips.none { it.id == id }) return this
        return ClipList(
            clips.map {
                when {
                    it.id == id -> it.copy(name = new, favouriteSince = it.favouriteSince ?: now.takeIf { new != null })
                    new != null && it.name != null && isSameName(it.name, new) -> it.copy(name = null)
                    else -> it
                }
            },
        )
    }

    /**
     * With a text that was written in the app, not copied: a favourite, with or without a name. It is one before the list is cut, or
     * the oldest copy would make room for it.
     */
    public fun saving(text: String, name: String, now: Long): ClipList {
        if (!isWorthKeeping(text)) return this
        val saved = ClipList(clips.with(text, now).map { if (it.text == text && !it.isFavourite) it.copy(favouriteSince = now) else it }).pruned(now)
        return if (clean(name).isEmpty()) saved else saved.withName(saved.clips.first { it.text == text }.id, name, now)
    }

    public fun without(id: String): ClipList = ClipList(clips.filter { it.id != id })

    /** Only the favourites are left. */
    public fun cleared(): ClipList = ClipList(clips.filter { it.isFavourite })

    public fun pruned(now: Long): ClipList {
        val kept = recent.take(MAX_RECENT).filter { now - it.copiedAt <= MAX_AGE }.mapTo(HashSet()) { it.id }
        return ClipList(clips.filter { it.isFavourite || it.id in kept })
    }

    public companion object {
        public const val MAX_RECENT: Int = 100
        internal const val MAX_AGE = 30L * 86_400_000

        /** In UTF-16 units, which every app counts alike. */
        private const val LONGEST = 10_000
        private const val LONGEST_NAME = 40

        public fun isWorthKeeping(text: String): Boolean = text.isNotBlank() && text.length <= LONGEST

        private fun clean(name: String) = name.tokens().joinToString(" ").takeCharacters(LONGEST_NAME).trimmed()

        /** "Home address" and "home-address" are the same name. "Work 🏠" and "Work 💼" are two, and so are "C++" and "C#". */
        private fun isSameName(a: String, b: String): Boolean {
            fun core(name: String) = name.lowercase().filter { !it.isSpace() && it !in "-‐‑" }.ifEmpty { name }
            return core(a) == core(b)
        }

        /** Whether two names are the same when they are said: nobody says 🏠. */
        internal fun soundsSame(a: String, b: String): Boolean = nameWords(a) == nameWords(b)

        /** What of a name is said: "Mum's" is Mum. One without letters is only itself. */
        internal fun nameWords(name: String): List<String> = name.lowercase().replace(OWNING, "$1").words().ifEmpty { listOf(name) }

        private val OWNING = Regex("""(\p{L})['’]s(?![\p{L}\p{M}\p{N}])""")
    }
}
