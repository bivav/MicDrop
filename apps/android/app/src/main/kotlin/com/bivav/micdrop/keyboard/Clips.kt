package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.Clip
import com.bivav.micdrop.core.ClipList
import com.bivav.micdrop.core.ClipboardStore
import com.bivav.micdrop.core.SavedText
import com.bivav.micdrop.core.SettingsStore
import com.bivav.micdrop.core.characters
import java.io.IOException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** What the clipboard panel shows. */
data class Copied(
    /** Copies are kept. */
    val isOn: Boolean = false,
    /** Null until it was read. */
    val list: ClipList? = null,
)

/** A copied text while it is edited, before and after the cursor. The keys type into it. */
data class Draft(val id: String, val before: String, val after: String = "") {
    val text: String get() = before + after
    val cursor: Int get() = before.length
    val canBeSaved: Boolean get() = ClipList.isWorthKeeping(text)

    /** Puts [new] in place of the last [replacing] UTF-16 units before the cursor. */
    fun typing(new: String, replacing: Int = 0): Draft = copy(before = before.dropLast(replacing) + new)

    /** Never between the parts of one character, as an emoji has. */
    fun withCursor(at: Int): Draft {
        val text = text
        var start = 0
        for (character in text.characters()) {
            if (start + character.length > at) break
            start += character.length
        }
        return copy(before = text.take(start), after = text.drop(start))
    }
}

/** The clipboard panel: keeps what is copied, types it again, and changes what is kept. */
class Clips(
    private val state: KeyboardState,
    private val typing: Typing,
    private val copies: Copies,
    private val settings: SettingsStore,
    private val store: ClipboardStore,
    private val scope: CoroutineScope,
    private val files: CoroutineDispatcher,
    private val now: () -> Long,
    private val go: (Screen) -> Unit,
) {
    /** One change after the other, so that the panel ends with the last. */
    private val turn = Mutex()
    private var copied
        get() = state.copied.value
        set(value) { state.copied.value = value }
    private val isOpen get() = state.screen.value == Screen.CLIPBOARD || state.draft.value != null

    /**
     * The panel opened to say which favourite an order meant. The one that is tapped is typed as the order would have, and is called
     * [name] from then on: the same order finds it.
     */
    private class Asked(val name: String?)

    private var asked: Asked? = null

    /** The keyboard came up. */
    fun opened(isOn: Boolean) {
        copied = Copied(isOn)
        noticed()
    }

    /** It went away. A text that was being edited stays as it was. */
    fun closed() {
        asked = null
        state.draft.value = null
        copied = copied.copy(list = null)
    }

    /** Something was copied, in any app. */
    fun noticed() = work { copies.look() }

    /** Does [work] with the files, then shows what they hold now. */
    private fun work(work: () -> Unit) {
        scope.launch {
            turn.withLock {
                val list = withContext(files) {
                    work()
                    store.list(now())
                }
                if (isOpen) copied = copied.copy(list = list)
            }
        }
    }

    // The panel

    /** The clipboard button. */
    fun show() {
        if (state.status.value.isPassword) return
        asked = null
        go(Screen.CLIPBOARD)
        work {}
    }

    /** The favourites, after every change made so far. */
    suspend fun saved(): List<SavedText> = turn.withLock { withContext(files) { store.list(now()).favourites.map(::SavedText) } }

    /** Which one did an order mean? */
    fun ask(name: String?) {
        show()
        asked = Asked(name)
    }

    /** The user is in another box. What was asked was about the one before. */
    fun stopAsking() {
        if (asked == null) return
        asked = null
        if (state.screen.value == Screen.CLIPBOARD) go(Screen.KEYS)
    }

    /** Back to the letters. */
    fun hide() {
        asked = null
        go(Screen.KEYS)
        typing.showPage(0)
    }

    fun turnOn() {
        copied = copied.copy(isOn = true)
        work {
            try {
                settings.update { it.copy(keepsClipboard = true) }
            } catch (_: IOException) {
                return@work // the storage is full
            }
            copies.look()
        }
    }

    fun type(clip: Clip) {
        typing.paste(clip.text, isSaid = asked != null)
        asked?.name?.let { name ->
            val now = now()
            // Only a favourite without a name gets one here.
            change { list -> if (list.favourites.any { it.id == clip.id && it.name == null }) list.withName(clip.id, name, now) else list }
        }
        hide()
    }

    fun setFavourite(clip: Clip, isFavourite: Boolean) = now().let { now -> change { it.withFavourite(clip.id, isFavourite, now) } }

    fun delete(clip: Clip) = change { it.without(clip.id) }

    /** All but the favourites. */
    fun clear() = change({ store.clear(now()) }) { it.cleared() }

    private fun change(save: ((ClipList) -> ClipList) -> Unit = { store.change(now(), it) }, change: (ClipList) -> ClipList) {
        copied = copied.copy(list = copied.list?.let(change)) // at once
        work {
            try {
                save(change)
            } catch (_: IOException) {
                // It stays as it was.
            }
        }
    }

    // Editing

    fun edit(clip: Clip) {
        if (state.isBare) state.withoutKeys.value = state.withoutKeys.value.copy(hasKeysOpen = true)
        state.draft.value = Draft(clip.id, clip.text)
        go(Screen.CLIPBOARD_EDIT)
        typing.targetChanged()
    }

    /** A tap in the text, [at] so many UTF-16 units from its start. */
    fun moveCursor(at: Int) {
        state.draft.value = state.draft.value?.withCursor(at)
        typing.cursorMovedInDraft()
    }

    /** ✓ */
    fun save() {
        val draft = state.draft.value?.takeIf { it.canBeSaved } ?: return
        change { it.editing(draft.id, draft.text) }
        stopEditing()
    }

    /** ✕ */
    fun stopEditing() {
        if (state.draft.value == null) return
        state.draft.value = null
        go(Screen.CLIPBOARD)
        typing.targetChanged()
    }

    /** The user went to a password box: nothing of this belongs there. */
    fun leave() {
        val wasEditing = state.draft.value != null
        if (!isOpen) return
        state.draft.value = null
        go(Screen.KEYS)
        if (wasEditing) typing.targetChanged()
    }
}
