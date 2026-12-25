package com.bivav.micdrop

import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import com.bivav.micdrop.keyboard.PhoneClipboard

/** What was copied last. Android tells it to the keyboard in use, and to an app that is on the screen. */
class AndroidClipboard(context: Context) : PhoneClipboard {
    private val manager = context.getSystemService(ClipboardManager::class.java)

    /** When it was copied. */
    override val marker: String? get() = manager.primaryClipDescription?.timestamp?.toString()

    override fun text(): String? {
        // The description comes without the text, so a secret isn't even read.
        if (manager.primaryClipDescription?.mayBeKept != true) return null
        // Something else may have been copied since.
        val clip = manager.primaryClip?.takeIf { it.description.mayBeKept } ?: return null
        val texts = List(clip.itemCount) { clip.getItemAt(it).text }.filterNotNull()
        return if (texts.isEmpty()) null else texts.joinToString("\n") // as Android pastes several
    }

    private val ClipDescription.mayBeKept: Boolean
        get() = extras?.getBoolean(IS_SENSITIVE) != true &&
            (hasMimeType(ClipDescription.MIMETYPE_TEXT_PLAIN) || hasMimeType(ClipDescription.MIMETYPE_TEXT_HTML))

    private companion object {
        /** `ClipDescription.EXTRA_IS_SENSITIVE`, which has a name since Android 13. Apps set it on older ones too. */
        const val IS_SENSITIVE = "android.content.extra.IS_SENSITIVE"
    }
}
