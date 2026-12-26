package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.MessageToFix
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.core.lengthToDelete
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** What the app in front lets a keyboard do with its text box: Android's `InputConnection`, or a pretend one in tests. */
interface Connection {
    /** The last [units] UTF-16 units before the cursor. Null when the app doesn't say. */
    fun before(units: Int): String?
    fun after(units: Int): String?

    /** Puts [text] at the cursor, in place of what is selected. */
    fun insert(text: String)
    fun delete(before: Int, after: Int)

    /** Presses the delete key, for apps that only understand keys and for deleting a selection. */
    fun pressDelete()

    /** Does what the return key is for here: sends, searches, or starts a line. */
    fun pressReturn()

    /** The app shows several edits as one. */
    fun together(edits: () -> Unit)
}

/** What kind of box it is, and what the keyboard may do in it. */
data class BoxKind(
    /** Ordinary writing: Fix and swiping work. Not a password, number, email or web address. */
    val holdsWriting: Boolean = true,
    /** Words are suggested. */
    val suggests: Boolean = true,
    /** The app asks keyboards to remember nothing (private browsing). */
    val isPrivate: Boolean = false,
    /** Nothing typed here is looked at, and there is no mic. */
    val isPassword: Boolean = false,
    val capitalizes: Boolean = true,
    /** Digits only: the keyboard opens on the symbols. */
    val isNumeric: Boolean = false,
    val returnLabel: String = Strings.Key.returnKey,
    /** Return is the main thing to do here (send, search). */
    val returnIsPrimary: Boolean = false,
    /** The app decides what return does. Otherwise it starts a line. */
    val returnActs: Boolean = false,
) {
    /** Words typed here are learned. */
    val learns: Boolean get() = suggests && !isPrivate
}

/**
 * The text around the cursor, as a copy that is kept up to date. Asking the app takes a moment, and longer when it is
 * busy, so a key press never does. Edits change the copy at once. Android then tells where the cursor went: when that is
 * where these edits put it, nothing is asked.
 *
 * Before more than one character is deleted, the app is asked again: nothing that can't be seen is ever deleted.
 */
class TextBox(private val scope: CoroutineScope) {
    /** Where the cursor is, as far as the keyboard can tell. */
    data class Place(val box: Int, val before: String, val after: String)

    private var connection: Connection? = null
    private var start = UNKNOWN
    private var end = UNKNOWN
    private var check: Job? = null
    private var beforeIsCut = false
    private var afterIsCut = false

    /** Changes with every box, so that nothing meant for one is typed into the next. */
    var id = 0
        private set

    /**
     * How often the app started the box afresh. Mostly it is the same one, but the boxes of a web page, and of apps built
     * like one, are all the same to Android, and nothing tells them apart.
     */
    var restarts = 0
        private set
    var kind = BoxKind()
        private set

    /** The end of the text before the cursor. Empty when there is none, when the app doesn't say, and for passwords. */
    var before = ""
        private set
    var after = ""
        private set
    var isReadable = false
        private set
    val hasSelection: Boolean get() = start != end
    val place: Place get() = Place(id, whole(before.takeLast(500)), after.take(50))

    /** Something other than this keyboard changed the text or moved the cursor. */
    var onChange: () -> Unit = {}

    /** The user went to a box, or the app started the same one afresh ([isSame]), as chats do after sending. */
    fun open(connection: Connection?, kind: BoxKind, isSame: Boolean, start: Int, end: Int) {
        if (isSame) restarts++ else id++
        this.connection = connection
        this.kind = kind
        this.start = start
        this.end = end
        check?.cancel()
        read()
    }

    fun close() {
        id++
        connection = null
        check?.cancel()
        read()
    }

    /** Android says where the cursor is now. */
    fun cursorMoved(oldStart: Int, start: Int, end: Int) {
        if (start == this.start && end == this.end) return
        // On the way to where the last keys put it: the app is still catching up.
        val isBehind = start == end && this.start == this.end &&
            (start in oldStart..this.start || start in this.start..oldStart)
        if (isBehind) return checkSoon()
        val hadSelection = hasSelection
        this.start = start
        this.end = end
        if (read() || hadSelection != hasSelection) onChange()
    }

    // Edits. The copy changes first: in MicDrop's own boxes, Android can say where the cursor went before an edit returns.

    fun insert(text: String) {
        if (connection == null || text.isEmpty()) return
        noteInserted(text)
        connection?.insert(text)
        checkSoon()
    }

    fun pressReturn() {
        connection?.pressReturn()
        checkSoon()
    }

    /** Deletes what is selected, or the character before the cursor. Returns what that was, as far as is known. */
    fun deleteBackward(): String {
        val length = if (hasSelection) 0 else lengthToDelete(before)
        if (length == 0) {
            if (hasSelection) moveTo(minOf(start, end))
            connection?.pressDelete()
            checkSoon()
            return ""
        }
        return before.takeLast(length).also { deleteBefore(length) }
    }

    /** Deletes [length] UTF-16 units that are known to be there. */
    private fun deleteBefore(length: Int) {
        noteDeleted(length)
        connection?.delete(length, 0)
        checkSoon()
    }

    /**
     * Puts [new] in place of [old], if that is really what stands before the cursor and nothing is selected. Otherwise
     * nothing changes and this returns false.
     */
    fun replaceBefore(old: String, new: String): Boolean = replaceAround(old, "", new)

    /** The same for [oldBefore] and [oldAfter] on both sides of the cursor, which ends up after [new]. */
    fun replaceAround(oldBefore: String, oldAfter: String, new: String): Boolean {
        val connection = connection ?: return false
        read(beforeUnits = maxOf(LIMIT, oldBefore.length + 1), afterUnits = maxOf(AFTER_LIMIT, oldAfter.length + 1))
        if (hasSelection || !before.endsWith(oldBefore) || !after.startsWith(oldAfter)) return false
        noteDeleted(oldBefore.length)
        after = after.drop(oldAfter.length)
        noteInserted(new)
        connection.together {
            if (oldBefore.isNotEmpty() || oldAfter.isNotEmpty()) connection.delete(oldBefore.length, oldAfter.length)
            if (new.isNotEmpty()) connection.insert(new)
        }
        checkSoon()
        return true
    }

    /** The whole message, freshly read. */
    fun message(): MessageToFix.Message {
        read(beforeUnits = 2 * MessageToFix.MAX_LENGTH, afterUnits = 2 * MessageToFix.MAX_AHEAD)
        return MessageToFix.around(before, after)
    }

    // The copy

    private fun noteInserted(text: String) {
        moveTo(if (start == UNKNOWN) UNKNOWN else minOf(start, end) + text.length)
        if (!isReadable) return
        before += text
        if (before.length > 4 * LIMIT) {
            before = before.takeLast(2 * LIMIT)
            beforeIsCut = true
        }
    }

    private fun noteDeleted(length: Int) {
        moveTo(if (start == UNKNOWN) UNKNOWN else maxOf(0, start - length))
        before = before.dropLast(length)
    }

    private fun moveTo(cursor: Int) {
        start = cursor
        end = cursor
    }

    /** Once the keys pause, compares the copy with the app: some apps change what is typed. */
    private fun checkSoon() {
        check?.cancel()
        check = scope.launch {
            delay(CHECK_DELAY)
            if (read()) onChange()
        }
    }

    /** True when the copy was wrong. Passwords are never read. */
    private fun read(beforeUnits: Int = LIMIT, afterUnits: Int = AFTER_LIMIT): Boolean {
        val connection = connection.takeIf { !kind.isPassword }
        val newBefore = connection?.before(beforeUnits)
        val newAfter = connection?.after(afterUnits).orEmpty()
        val old = Triple(isReadable, before, after)
        // The copy can hold more than was asked for now, or less when much of it was deleted.
        val isSame = isReadable == (newBefore != null) &&
            (whole(before.takeLast(beforeUnits)) == whole(newBefore.orEmpty()) || beforeIsCut && newBefore.orEmpty().endsWith(before)) &&
            (after.take(afterUnits) == newAfter || afterIsCut && newAfter.startsWith(after))
        isReadable = newBefore != null
        before = whole(newBefore.orEmpty())
        after = newAfter
        beforeIsCut = newBefore.orEmpty().length >= beforeUnits
        afterIsCut = newAfter.length >= afterUnits
        return !isSame && old != Triple(isReadable, before, after)
    }

    /** Without half an emoji at the start, where the text was cut. */
    private fun whole(text: String) = if (text.firstOrNull()?.isLowSurrogate() == true) text.drop(1) else text

    private companion object {
        const val UNKNOWN = -1

        /** As much as a run of typed words can hold (see `TypedRun`), and a little more. */
        const val LIMIT = 1100
        const val AFTER_LIMIT = 100
        const val CHECK_DELAY = 300L
    }
}
