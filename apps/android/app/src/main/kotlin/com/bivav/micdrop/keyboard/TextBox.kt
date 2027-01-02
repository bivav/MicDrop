package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.EditHistory
import com.bivav.micdrop.core.MessageToFix
import com.bivav.micdrop.core.characters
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

    /** What is selected. Null when the app doesn't say. */
    fun selected(): String?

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
 *
 * It remembers what the keyboard changed, so that it can be undone. Only in memory, and nothing of a password.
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
    private var edits = EditHistory()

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
        if (!isSame) forgetEdits()
        this.connection = connection
        this.kind = kind
        this.start = start
        this.end = end
        check?.cancel()
        if (read()) forgetEdits() // sent, or another box of the same web page
    }

    fun close() {
        id++
        forgetEdits()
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

    /** [kind]: what of it is undone at once. */
    fun insert(text: String, kind: EditHistory.Kind = EditHistory.Kind.Typing) {
        if (connection == null || text.isEmpty()) return
        remember(selected(), text, before, after, kind)
        noteInserted(text)
        connection?.insert(text)
        checkSoon()
    }

    fun pressReturn() {
        forgetEdits() // it is sent, and Redo would type it once more
        connection?.pressReturn()
        checkSoon()
    }

    /** Deletes what is selected, or the character before the cursor. Returns what that was, as far as is known. */
    fun deleteBackward(): String {
        val length = if (hasSelection) 0 else lengthToDelete(before)
        if (length == 0) {
            remember(selected(), "", before, after, EditHistory.Kind.Deleting)
            if (hasSelection) moveTo(minOf(start, end))
            connection?.pressDelete()
            checkSoon()
            return ""
        }
        return before.takeLast(length).also { deleteBefore(length) }
    }

    /** Deletes [length] UTF-16 units that are known to be there. */
    private fun deleteBefore(length: Int) {
        remember(before.takeLast(length), "", before.dropLast(length), after, EditHistory.Kind.Deleting)
        noteDeleted(length)
        connection?.delete(length, 0)
        checkSoon()
    }

    /**
     * Puts [new] in place of [old], if that is really what stands before the cursor and nothing is selected. Otherwise
     * nothing changes and this returns false.
     */
    fun replaceBefore(old: String, new: String, kind: EditHistory.Kind = EditHistory.Kind.Typing): Boolean = replaceAround(old, "", new, kind, kept = 0)

    /**
     * The same for a whole message, of which [beforeCursor] is before the cursor. Everything before the first difference
     * stays: mentions and formatting there survive. The cursor ends up after it.
     */
    fun replaceMessage(old: String, beforeCursor: Int, new: String, kind: EditHistory.Kind?): Boolean {
        val kept = minOf(MessageToFix.edit(old, new).kept.length, beforeCursor)
        return replaceAround(old.take(beforeCursor), old.substring(beforeCursor), new, kind, kept)
    }

    /**
     * [all] and [oldAfter] have to be on both sides of the cursor, and [whole] goes in their place. The first [kept] units
     * are the same in both and aren't touched. [kind]: null when it isn't a step of its own.
     */
    private fun replaceAround(all: String, oldAfter: String, whole: String, kind: EditHistory.Kind?, kept: Int): Boolean {
        val connection = connection ?: return false
        read(beforeUnits = maxOf(LIMIT, all.length + 1), afterUnits = maxOf(AFTER_LIMIT, oldAfter.length + 1))
        if (hasSelection || !before.endsWith(all) || !after.startsWith(oldAfter)) return false
        val oldBefore = all.substring(kept)
        val new = whole.substring(kept)
        if (kind != null) remember(oldBefore + oldAfter, new, before.dropLast(oldBefore.length), after.drop(oldAfter.length), kind)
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

    /** The whole message, freshly read. Of a very long one the end, or [maxLength] of it. */
    fun message(maxLength: Int = MessageToFix.MAX_LENGTH, maxAhead: Int = MessageToFix.MAX_AHEAD): MessageToFix.Message {
        read(beforeUnits = 2 * maxLength, afterUnits = 2 * maxAhead)
        val message = MessageToFix.around(before, after, maxLength, maxAhead)
        return if (beforeIsCut || afterIsCut) message.copy(isWhole = false) else message
    }

    /** What an order is about. */
    data class Found(val message: MessageToFix.Message, val isPicked: Boolean, val place: Place)

    /** The selected text, or all of it. Null when something is selected that is longer than [maxLength], or that the app doesn't tell. */
    fun find(maxLength: Int): Found? {
        if (!hasSelection) return message(maxLength, maxLength).let { Found(it, isPicked = false, place) }
        read()
        val picked = selected()?.takeIf { it.length <= 2 * maxLength && it.characters().size <= maxLength } ?: return null
        return Found(MessageToFix.Message(picked, beforeCursor = 0), isPicked = true, place)
    }

    /** Puts [new] in the place of what was [found], as long as nothing of it changed. */
    fun replace(found: Found, new: String, maxLength: Int, kind: EditHistory.Kind): Boolean {
        if (find(maxLength) != found) return false
        val old = found.message
        if (!found.isPicked) return replaceMessage(old.text, old.beforeCursor, new, kind)
        remember(old.text, new, before, after, kind)
        noteInserted(new)
        if (new.isEmpty()) connection?.pressDelete() else connection?.insert(new)
        checkSoon()
        return true
    }

    // Undo and redo

    /** Before the copy changes. [removed]: null when the app doesn't say what goes, so nothing up to here can be put back. */
    private fun remember(removed: String?, inserted: String, lead: String, tail: String, kind: EditHistory.Kind) {
        if (isReadable && removed != null) edits.add(removed, inserted, lead, tail, kind) else forgetEdits()
    }

    fun forgetEdits() {
        edits = EditHistory()
    }

    private fun selected(): String? = if (hasSelection) connection.takeIf { !kind.isPassword }?.selected()?.ifEmpty { null } else ""

    /** The step that is next, when what it put there is still right before the cursor. */
    private fun step(isBack: Boolean): EditHistory.Step? {
        if (!isReadable || hasSelection) return null
        val step = (if (isBack) edits.undoable(before, after) else edits.redoable(before, after)) ?: return null
        val there = if (isBack) step.inserted else step.removed
        return step.takeIf { before.endsWith(there) || beforeIsCut && there.endsWith(before) }
    }

    /** There is something to undo ([isBack]), or to do again. */
    fun canWalk(isBack: Boolean): Boolean = step(isBack) != null

    /** Takes the last step back, or does it again. Returns it, or null when nothing changed. */
    fun walk(isBack: Boolean): EditHistory.Step? {
        val step = step(isBack) ?: return null
        val old = if (isBack) step.inserted else step.removed
        val new = if (isBack) step.removed else step.inserted
        if (!replaceMessage(old, old.length, new, kind = null)) return null
        if (isBack) edits.undo() else edits.redo()
        return step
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
