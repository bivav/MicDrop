package com.bivav.micdrop

import android.Manifest
import android.content.Context
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.provider.ContactsContract
import android.provider.ContactsContract.CommonDataKinds.StructuredName
import androidx.core.content.edit
import com.bivav.micdrop.keyboard.Shortcut

/**
 * The names of the user's contacts, to finish them while typing. Read only while Android allows it and the user wants it, kept in
 * memory only, and never logged or sent. [choices] holds what the user answered.
 */
open class ContactNames(private val context: Context, private val choices: SharedPreferences) {
    /** By Android. */
    open val isAllowed: Boolean get() = context.checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED

    /** The switch in Settings. */
    val isOn: Boolean get() = isAllowed && !choices.getBoolean(OFF, false)

    /** Asked once, and never again. */
    var wasOffered: Boolean
        get() = choices.getBoolean(OFFERED, false)
        set(value) = choices.edit { putBoolean(OFFERED, value) }

    fun turn(isOn: Boolean) {
        choices.edit { putBoolean(OFF, !isOn) }
        if (!isOn) forget()
    }

    @Volatile private var known: List<Shortcut>? = null
    private var isWatching = false
    private val watcher = object : ContentObserver(null) {
        override fun onChange(selfChange: Boolean) = forget()
    }

    private fun forget() {
        known = null
    }

    /** Takes a moment the first time, and after a contact changed. */
    fun shortcuts(): List<Shortcut> {
        if (!isOn) return emptyList<Shortcut>().also { forget() }
        known?.let { return it }
        return try {
            words(read()).map { Shortcut(it, it) }.also { known = it }
        } catch (_: RuntimeException) {
            emptyList() // taken away meanwhile, or a phone without contacts: the keyboard works without
        }
    }

    /** Every part of every name. */
    protected open fun read(): List<String> {
        if (!isWatching) {
            context.contentResolver.registerContentObserver(ContactsContract.Contacts.CONTENT_URI, true, watcher)
            isWatching = true
        }
        return context.contentResolver.query(
            ContactsContract.Data.CONTENT_URI, arrayOf(StructuredName.GIVEN_NAME, StructuredName.MIDDLE_NAME, StructuredName.FAMILY_NAME),
            "${ContactsContract.Data.MIMETYPE} = ?", arrayOf(StructuredName.CONTENT_ITEM_TYPE), null,
        )?.use { rows ->
            buildList { while (rows.moveToNext()) for (part in 0 until rows.columnCount) rows.getString(part)?.let(::add) }
        }.orEmpty()
    }

    companion object {
        private const val OFF = "off"
        private const val OFFERED = "offered"

        /** Each word of [names] once, as it is written there. Initials, numbers and signs are no names. */
        fun words(names: List<String>): List<String> = names.asSequence()
            .flatMap { it.split(' ', '\u00A0', ',', '(', ')', '/') }
            .map { it.trim('.', '"', '\'', '-') }
            .filter { word -> word.length > 1 && word.all { it.isLetter() || Character.getType(it) == Character.NON_SPACING_MARK.toInt() || it in "'’-" } }
            .distinctBy { it.lowercase() }
            .toList()
    }
}
