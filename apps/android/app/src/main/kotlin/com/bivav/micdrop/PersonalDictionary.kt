package com.bivav.micdrop

import android.content.Context
import android.provider.UserDictionary.Words
import com.bivav.micdrop.keyboard.Shortcut

/** The words and shortcuts the user keeps in Android's settings. Android gives them to keyboards that are turned on, without a permission. */
class PersonalDictionary(private val context: Context) {
    /** Empty when there are none, or when this phone doesn't give them. */
    fun shortcuts(): List<Shortcut> = try {
        context.contentResolver.query(Words.CONTENT_URI, arrayOf(Words.WORD, Words.SHORTCUT), null, null, null)?.use { rows ->
            buildList {
                while (rows.moveToNext()) {
                    val word = rows.getString(0)?.trim().orEmpty()
                    if (word.isNotEmpty()) add(Shortcut(rows.getString(1)?.trim().orEmpty().ifEmpty { word }, word))
                }
            }
        }.orEmpty()
    } catch (_: RuntimeException) {
        emptyList() // some makers leave it out or lock it: the keyboard works without
    }
}
