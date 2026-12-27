package com.bivav.micdrop.keyboard

import android.text.InputType
import android.view.KeyEvent
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import com.bivav.micdrop.core.generated.Strings

/** The text box in the app in front. When that app is gone or hangs, Android answers with nothing and edits do nothing. */
class ImeConnection(
    private val connection: InputConnection,
    private val info: EditorInfo,
    private val pressKey: (code: Int) -> Unit,
) : Connection {
    /** A game or a terminal, say: it only wants key presses, and what it says about its text is always "nothing". */
    private val wantsOnlyKeys = info.inputType == InputType.TYPE_NULL

    override fun before(units: Int): String? = if (wantsOnlyKeys) null else connection.getTextBeforeCursor(units, 0)?.toString()
    override fun after(units: Int): String? = if (wantsOnlyKeys) null else connection.getTextAfterCursor(units, 0)?.toString()
    override fun selected(): String? = if (wantsOnlyKeys) null else connection.getSelectedText(0)?.toString()

    override fun insert(text: String) {
        connection.commitText(text, 1)
    }

    override fun delete(before: Int, after: Int) {
        connection.deleteSurroundingText(before, after)
    }

    override fun pressDelete() = pressKey(KeyEvent.KEYCODE_DEL)

    override fun pressReturn() {
        val action = info.returnAction
        if (action != null) connection.performEditorAction(action) else pressKey(KeyEvent.KEYCODE_ENTER)
    }

    override fun together(edits: () -> Unit) {
        connection.beginBatchEdit()
        try {
            edits()
        } finally {
            connection.endBatchEdit()
        }
    }
}

/** What return asks the app to do, if anything. */
private val EditorInfo.returnAction: Int?
    get() {
        if (imeOptions and EditorInfo.IME_FLAG_NO_ENTER_ACTION != 0) return null
        if (actionLabel != null && actionId != 0) return actionId
        val action = imeOptions and EditorInfo.IME_MASK_ACTION
        return action.takeIf { it != EditorInfo.IME_ACTION_NONE && it != EditorInfo.IME_ACTION_UNSPECIFIED }
    }

fun boxKind(info: EditorInfo): BoxKind {
    val type = info.inputType and InputType.TYPE_MASK_CLASS
    val variation = info.inputType and InputType.TYPE_MASK_VARIATION
    fun flag(flag: Int) = type == InputType.TYPE_CLASS_TEXT && info.inputType and flag != 0
    val isPassword = when (type) {
        InputType.TYPE_CLASS_TEXT -> variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
            variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD || variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD
        InputType.TYPE_CLASS_NUMBER -> variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD
        else -> false
    }
    val holdsWriting = type == InputType.TYPE_CLASS_TEXT && !isPassword && variation != InputType.TYPE_TEXT_VARIATION_URI &&
        variation != InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS && variation != InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS &&
        variation != InputType.TYPE_TEXT_VARIATION_FILTER
    val action = info.returnAction
    return BoxKind(
        holdsWriting = holdsWriting,
        suggests = holdsWriting && !flag(InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS),
        isPrivate = isPassword || info.imeOptions and EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING != 0,
        isPassword = isPassword,
        capitalizes = holdsWriting && (flag(InputType.TYPE_TEXT_FLAG_CAP_SENTENCES) || flag(InputType.TYPE_TEXT_FLAG_CAP_WORDS) ||
            flag(InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS)),
        isNumeric = type == InputType.TYPE_CLASS_NUMBER || type == InputType.TYPE_CLASS_PHONE || type == InputType.TYPE_CLASS_DATETIME,
        returnLabel = when (action) {
            null -> Strings.Key.returnKey
            EditorInfo.IME_ACTION_GO -> Strings.Key.go
            EditorInfo.IME_ACTION_SEARCH -> Strings.Key.search
            EditorInfo.IME_ACTION_SEND -> Strings.Key.send
            EditorInfo.IME_ACTION_NEXT -> Strings.Key.next
            EditorInfo.IME_ACTION_PREVIOUS -> Strings.Key.previous
            EditorInfo.IME_ACTION_DONE -> Strings.Key.done
            else -> info.actionLabel?.toString() ?: Strings.Key.returnKey
        },
        returnIsPrimary = action != null,
        returnActs = action != null || !flag(InputType.TYPE_TEXT_FLAG_MULTI_LINE),
    )
}
