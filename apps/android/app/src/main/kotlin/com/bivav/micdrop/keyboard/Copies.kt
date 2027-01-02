package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.ClipboardStore
import com.bivav.micdrop.core.SettingsStore
import java.io.IOException

/** What was copied last, in any app: Android's clipboard, or a pretend one in tests. */
interface PhoneClipboard {
    /** Another one with every copy, and null when there is nothing. Asking for it doesn't read what was copied. */
    val marker: String?

    /** Exactly what was copied. Null when it isn't text, or when it is marked as secret. */
    fun text(): String?

    fun copy(text: String)
}

/** Keeps what is copied, while that is turned on. The keyboard and the app's settings both use it. */
class Copies(
    private val clipboard: PhoneClipboard,
    private val settings: SettingsStore,
    private val store: ClipboardStore,
    private val now: () -> Long = System::currentTimeMillis,
) {
    /** Looks at the clipboard, once for every copy. Reads files, so not on the main thread. */
    fun look() {
        if (!settings.load().keepsClipboard) return
        val marker = clipboard.marker ?: return
        if (!store.isNew(marker)) return
        try {
            store.take(clipboard.text(), marker, now())
        } catch (_: IOException) {
            // The storage is full. It isn't kept.
        }
    }
}
