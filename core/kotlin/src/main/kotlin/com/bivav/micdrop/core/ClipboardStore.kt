package com.bivav.micdrop.core

import java.io.File
import java.io.IOException
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException

/**
 * Keeps a [ClipList] in `clips.json`. Read from the disk every time, so the app and the keyboard see each other's changes.
 * They run in one process, and one lock makes them take turns.
 */
public class ClipboardStore(private val directory: File) {
    @Serializable
    private data class Saved(
        val list: ClipList = ClipList(),
        /** The copy that was looked at last, as the phone tells them apart. */
        val seen: String? = null,
    )

    private val file = File(directory, "clips.json")

    public fun list(now: Long): ClipList = (loadOrNull() ?: Saved()).list.pruned(now)

    /** Whether this copy wasn't looked at yet. [marker] is what the phone tells copies apart with. */
    public fun isNew(marker: String): Boolean = loadOrNull()?.seen != marker

    /**
     * Keeps a copy, once. [text] is null when it isn't text or is secret: then it only counts as seen.
     * @throws IOException
     */
    public fun take(text: String?, marker: String, now: Long): Unit = synchronized(lock) {
        val saved = load()
        if (saved.seen == marker) return
        JsonFile.deleteDamaged(file, now - ClipList.MAX_AGE)
        val list = if (text == null) saved.list else saved.list.adding(text, now)
        save(Saved(list.pruned(now), marker))
    }

    /** @throws IOException */
    public fun change(now: Long, change: (ClipList) -> ClipList): ClipList = synchronized(lock) {
        val saved = load()
        val list = change(saved.list).pruned(now)
        save(saved.copy(list = list))
        list
    }

    /** Whether [clear] would take anything away: a damaged file holds copies as well. */
    public fun canClear(now: Long): Boolean = synchronized(lock) { list(now).recent.isNotEmpty() || JsonFile.hasDamaged(file) }

    /**
     * All but the favourites. A damaged file that was set aside goes too.
     * @throws IOException
     */
    public fun clear(now: Long): ClipList = synchronized(lock) {
        change(now) { it.cleared() }.also { JsonFile.deleteDamaged(file) }
    }

    private fun loadOrNull(): Saved? = synchronized(lock) {
        try {
            load()
        } catch (_: IOException) {
            null
        }
    }

    /** Empty when there is no file yet. A damaged one is set aside. When it can't be read this throws, so a change never overwrites it. */
    private fun load(): Saved {
        if (!file.exists()) return Saved()
        val text = file.readText()
        return try {
            JsonFile.json.decodeFromString(Saved.serializer(), text)
        } catch (_: SerializationException) {
            JsonFile.setAside(file)
            Saved()
        }
    }

    private fun save(saved: Saved) {
        directory.mkdirs()
        JsonFile.writeWhole(file, JsonFile.json.encodeToString(Saved.serializer(), saved))
    }

    private companion object {
        val lock = Any()
    }
}
