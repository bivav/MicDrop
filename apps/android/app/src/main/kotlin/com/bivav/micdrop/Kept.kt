package com.bivav.micdrop

import java.io.File

/**
 * The folder that is part of the phone's backups, as on an iPhone: History, the learned words, the settings and the emoji used last.
 * `backup_rules.xml` names it, and nothing else. The key and the clipboard stay in the folder Android never backs up.
 */
object Kept {
    const val FOLDER = "kept"
    private val names = listOf("history", "learned-words", "settings", "emoji")

    /** Moves there what older versions kept in [old]. What is in [new] already is never written over. */
    fun folder(old: File, new: File): File {
        new.mkdirs()
        val left = old.listFiles().orEmpty().filter { file -> names.any { file.name == it || file.name.startsWith("$it.") } }
        for (file in left) {
            val place = File(new, file.name)
            if (place.exists() || file.renameTo(place)) continue
            // Not on the same disk, or something is in the way. The old one goes only once all of it was copied.
            val copy = File(new, file.name + ".moving").apply { deleteRecursively() }
            if (file.copyRecursively(copy, onError = { _, _ -> OnErrorAction.TERMINATE }) && copy.renameTo(place)) file.deleteRecursively()
        }
        return new
    }
}
