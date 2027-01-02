package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.EditHistory
import com.bivav.micdrop.core.MessageToFix
import com.bivav.micdrop.core.ShiftState
import com.bivav.micdrop.core.TypedRun
import com.bivav.micdrop.core.TypingContext
import com.bivav.micdrop.core.TypingRules
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.lengthToDelete
import java.util.UUID
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** What the keys do: letters, shift, pages, space, delete, and the suggestions and learning that follow from them. */
class Typing(
    private val box: TextBox,
    private val state: KeyboardState,
    private val words: WordSuggester,
    private val scope: CoroutineScope,
    background: CoroutineDispatcher,
    private val feedback: Feedback,
    /** Milliseconds on a clock that never jumps. */
    private val uptime: () -> Long,
) {
    /** Called before the keyboard changes the text, other than by dictation, Fix, the row or Undo. */
    var onEdit: () -> Unit = {}

    /** A key was touched. Return and Delete aren't writing. */
    var onTyped: (isWriting: Boolean, isDeleting: Boolean) -> Unit = { _, _ -> }

    /** The word swiped last, while it can be swapped or taken back. */
    val swiping = Swiping(box, state, words, scope, background, feedback, this)

    /** What was typed by hand since the last dictation or change of box. */
    var run = TypedRun()
        private set
    private var runBox = 0

    /** The space before the cursor came with a picked suggestion or a swiped word. */
    var endsWithAutoSpace = false
    private var shiftIsHeld = false
    private var typedDuringShiftHold = false
    private var lastShiftTap: Long? = null
    private var lastSpaceTap: Long? = null
    private var deleting: Job? = null
    private var suggesting: Job? = null
    private var suggested: TypingContext? = null

    private val isSearching get() = state.screen.value == Screen.EMOJI_SEARCH
    private var draft
        get() = state.draft.value
        set(value) { state.draft.value = value }
    private var keys
        get() = state.keys.value
        set(value) { state.keys.value = value }

    /** What key targeting judges the next tap by. */
    val textBeforeCursor: String get() = if (isSearching) state.emojiQuery.value else textBefore

    /** Before the cursor, wherever the keys type to. */
    private val textBefore: String get() = draft?.before ?: box.before

    // Letters

    fun type(character: String) {
        if (keys.page == 0) keys = keys.copy(shift = TypingRules.shiftBeforeCharacter(keys.shift, shiftIsHeld))
        val text = if (keys.page == 0 && keys.shift != ShiftState.OFF) character.uppercase() else character
        if (isSearching) {
            state.emojiQuery.value += text
            shiftAfterCharacter()
        } else {
            insert(text)
        }
    }

    /** Types into the app, also while searching emoji. Or into the copied text that is being edited. */
    fun insert(text: String) {
        draft?.let {
            draft = it.typing(text)
            lastSpaceTap = null
            return shiftAfterCharacter()
        }
        onEdit()
        // Punctuation goes right after the picked word, in place of its space.
        if (endsWithAutoSpace && text in AFTER_WORD && box.replaceBefore(" ", text)) {
            note(text, deleting = " ")
        } else {
            box.insert(text)
            note(text)
        }
        lastSpaceTap = null
        shiftAfterCharacter()
    }

    /** Puts a copied text there exactly as it is. It wasn't typed by hand, so it teaches nothing. */
    fun paste(text: String) {
        onEdit()
        resetRun()
        box.insert(text, EditHistory.Kind.Whole(UUID.randomUUID().toString()))
        updateCanRewrite()
        updateCapitals()
    }

    /** The text now ends in a character that never starts a sentence, so there is no need to look at it. */
    fun shiftAfterCharacter() {
        if (shiftIsHeld) typedDuringShiftHold = true
        keys = keys.copy(shift = TypingRules.shiftAfterCharacter(keys.shift, shiftIsHeld))
    }

    fun space() {
        if (isSearching) {
            val query = state.emojiQuery.value
            if (query.isNotEmpty() && !query.endsWith(" ")) state.emojiQuery.value += " "
            keys = keys.copy(page = 0)
            return
        }
        draft?.let { return spaceInDraft(it) }
        onEdit()
        val now = uptime()
        val last = lastSpaceTap
        var isFirst = true
        if (endsWithAutoSpace && box.before.endsWith(" ")) {
            // The picked word already brought its space: this tap is that space.
            endsWithAutoSpace = false
            swiping.keep()
        } else if (last != null && now - last < Design.Time.doubleSpace && TypingRules.doubleSpaceReplacement(box.before) &&
            box.replaceBefore(" ", ". ")
        ) {
            note(". ", deleting = " ")
            isFirst = false
        } else {
            box.insert(" ")
            note(" ")
        }
        lastSpaceTap = if (isFirst) now else null
        keys = keys.copy(page = 0)
        updateCapitals()
    }

    private fun spaceInDraft(draft: Draft) {
        val now = uptime()
        val isSecond = lastSpaceTap?.let { now - it < Design.Time.doubleSpace } == true && TypingRules.doubleSpaceReplacement(draft.before)
        this.draft = if (isSecond) draft.typing(". ", replacing = 1) else draft.typing(" ")
        lastSpaceTap = if (isSecond) null else now
        keys = keys.copy(page = 0)
        updateCapitals()
    }

    /** Starts a line. What else return can do (send, search) is up to [KeyboardController.returnKey]. */
    fun newLine() {
        val draft = draft
        if (draft != null) {
            this.draft = draft.typing("\n")
        } else {
            onEdit()
            box.insert("\n")
            note("\n")
        }
        lastSpaceTap = null
        updateCapitals()
    }

    // Deleting

    fun backspace() {
        if (isSearching) {
            state.emojiQuery.value = state.emojiQuery.value.let { it.dropLast(lengthToDelete(it)) }
            return
        }
        draft?.let { return deleteInDraft(it, lengthToDelete(it.before)) }
        if (swiping.takeBack()) return
        onEdit()
        note("", deleting = box.deleteBackward())
        lastSpaceTap = null
        updateCapitals()
    }

    fun deleteWord() {
        if (isSearching) {
            state.emojiQuery.value = withoutLastWord(state.emojiQuery.value)
            return
        }
        draft?.let { return deleteInDraft(it, it.before.length - withoutLastWord(it.before).length) }
        onEdit()
        val word = box.before.substring(withoutLastWord(box.before).length)
        if (word.isEmpty() || !box.replaceBefore(word, "", EditHistory.Kind.Deleting)) return backspace()
        note("", deleting = word)
        lastSpaceTap = null
        updateCapitals()
    }

    private fun deleteInDraft(draft: Draft, length: Int) {
        this.draft = draft.typing("", replacing = length)
        cursorMovedInDraft()
    }

    /** After a tap in the copied text that is being edited, too. */
    fun cursorMovedInDraft() {
        lastSpaceTap = null
        updateCapitals()
    }

    private fun withoutLastWord(text: String) = text.trimEnd().dropLastWhile { !it.isWhitespace() }

    /** Deletes once, again and again after a moment, and whole words after a while. */
    fun startDeleting() {
        deleting?.cancel()
        backspace()
        val start = uptime()
        deleting = scope.launch {
            delay(DELETE_REPEATS_AFTER)
            while (hasTextToDelete) {
                if (uptime() - start >= DELETE_WORDS_AFTER) deleteWord() else backspace()
                delay(DELETE_EVERY)
            }
        }
    }

    fun stopDeleting() {
        deleting?.cancel()
        deleting = null
    }

    private val hasTextToDelete: Boolean
        get() = when {
            isSearching -> state.emojiQuery.value.isNotEmpty()
            draft != null -> textBefore.isNotEmpty()
            else -> !box.isReadable || box.before.isNotEmpty()
        }

    // Shift and pages

    fun tapShift() {
        val now = uptime()
        val isDouble = lastShiftTap?.let { now - it < Design.Time.doubleTapShift } ?: false
        keys = keys.copy(shift = TypingRules.nextShift(keys.shift, isDouble))
        lastShiftTap = if (isDouble) null else now
    }

    /** Shift is held down, after [tapShift]: letters are capitals until it lifts. */
    fun holdShift() {
        shiftIsHeld = true
        typedDuringShiftHold = false
    }

    /** [letterPressed]: a letter is still under a finger. */
    fun releaseShift(letterPressed: Boolean = false) {
        if (!shiftIsHeld) return
        shiftIsHeld = false
        keys = keys.copy(shift = TypingRules.shiftAfterHoldRelease(keys.shift, typedDuringShiftHold, letterPressed))
        typedDuringShiftHold = false
    }

    fun showPage(page: Int) {
        keys = keys.copy(page = page)
        if (page == 0) updateCapitals()
    }

    fun updateCapitals() {
        if (isSearching || keys.shift == ShiftState.LOCKED || shiftIsHeld) return
        val starts = (draft != null || box.kind.capitalizes) && TypingRules.shouldAutoCapitalize(textBefore)
        keys = keys.copy(shift = if (starts) ShiftState.ONCE else ShiftState.OFF)
    }

    /** What [swiping] types next is written in. */
    fun shiftForSwipe(before: String, startsWithSpace: Boolean): ShiftState {
        // Right after "Hi." shift is still off: the space that starts a sentence comes with the word.
        val startsSentence = keys.shift == ShiftState.OFF && startsWithSpace && box.kind.capitalizes &&
            TypingRules.shouldAutoCapitalize(before)
        return if (startsSentence) ShiftState.ONCE else TypingRules.shiftBeforeCharacter(keys.shift, shiftIsHeld)
    }

    /** Emoji search or editing a copied text began or ended: the keys now type somewhere else, so nothing carries over. */
    fun targetChanged() {
        stopDeleting()
        state.emojiQuery.value = ""
        lastSpaceTap = null
        keys = keys.copy(page = 0, shift = if (isSearching) ShiftState.OFF else keys.shift)
        updateCapitals()
    }

    // What was typed

    /** The keyboard put [inserted] in place of [deleting]. */
    fun note(inserted: String, deleting: String = "") {
        swiping.forget()
        if (run.text.isEmpty() && inserted.isNotEmpty()) runBox = box.id
        if (box.isReadable) {
            run.deleteBackward(deleting.length)
            if (inserted.isNotEmpty()) run.insert(inserted, box.before.dropLast(inserted.length).takeLast(8))
        }
        endsWithAutoSpace = false
        lastSpaceTap = null
        state.status.value = state.status.value.copy(isTyping = true, canRewrite = canRewrite())
        updateSuggestions()
        onTyped(inserted.isNotEmpty() && inserted != "\n", inserted.isEmpty())
    }

    /** Takes back the line that return began after [before]. False when there is none, or something came after it. */
    fun takeBackLine(before: String): Boolean {
        if (box.before != before + "\n" || box.after.isNotEmpty() || !box.replaceBefore("\n", "")) return false
        note("", deleting = "\n")
        updateCapitals()
        return true
    }

    /** Forgets the run, after learning its words. [stillTyping]: only the cursor moved. */
    fun resetRun(stillTyping: Boolean = false, learns: Boolean = box.kind.learns) {
        if (learns && run.text.isNotEmpty()) {
            val text = run.wholeWords
            // The same box, now empty: the message was sent, so its last word was finished.
            val isComplete = box.id == runBox && box.isReadable && box.before.isEmpty()
            scope.launch { words.learn(text, isComplete) }
        }
        setRun("")
        swiping.forget()
        if (!stillTyping) state.status.value = state.status.value.copy(isTyping = false)
        updateSuggestions()
    }

    /** Fix wrote [text] in place of what was typed. */
    fun setRun(text: String) {
        run = TypedRun(text)
        runBox = box.id
        endsWithAutoSpace = false
        lastSpaceTap = null
        updateCanRewrite()
    }

    /** Undo or Redo put [new] in place of [old]. [isTyped]: both were typed by hand. */
    fun walked(old: String, new: String, isTyped: Boolean) {
        swiping.forget()
        if (!run.text.endsWith(old)) {
            setRun("")
        } else if (isTyped || new.isEmpty()) {
            if (run.text.isEmpty()) runBox = box.id
            run.deleteBackward(old.length)
            if (new.isNotEmpty()) run.insert(new, box.before.dropLast(new.length).takeLast(8))
        } else {
            resetRun(stillTyping = true) // what came back may be a dictation or a copied text: nothing to learn from
        }
        endsWithAutoSpace = false
        lastSpaceTap = null
        updateCanRewrite()
        updateSuggestions()
        updateCapitals()
    }

    /** Something else changed the text or the cursor. [wasLearning]: whether the words of the box before may be learned. */
    fun textChanged(wasLearning: Boolean) {
        val isSameBox = box.id == runBox
        if (run.text.isNotEmpty() && !(isSameBox && TypingRules.canReplace(box.before, run.text, if (box.hasSelection) "x" else null))) {
            resetRun(stillTyping = isSameBox, learns = wasLearning)
        }
        updateCanRewrite()
        updateSuggestions()
        updateCapitals()
    }

    fun updateCanRewrite() {
        state.status.value = state.status.value.copy(canRewrite = canRewrite())
    }

    private fun canRewrite() = box.kind.holdsWriting &&
        (MessageToFix.isWorthFixing(box.before.takeLast(GLANCE)) || MessageToFix.isWorthFixing(box.before) ||
            MessageToFix.isWorthFixing(box.after))

    fun close() {
        stopDeleting()
        suggesting?.cancel()
        swiping.cancel()
        shiftIsHeld = false
        typedDuringShiftHold = false
        resetRun()
    }

    // Suggestions

    /** Looks up suggestions for the text before the cursor. A newer key cancels it. */
    fun updateSuggestions() {
        suggesting?.cancel()
        if (swiping.showsItsOwnWords()) {
            suggested = null
            return
        }
        if (!state.status.value.isTyping) return clearSuggestions()
        if (box.before.isEmpty() || !box.kind.suggests) {
            state.status.value = state.status.value.copy(isTyping = false)
            return clearSuggestions()
        }
        if (box.hasSelection) return clearSuggestions()
        val before = box.before.takeLast(SUGGESTION_CONTEXT)
        val context = TypingContext(before, box.after)
        if (context == suggested) return
        suggesting = scope.launch {
            val found = words.suggestions(context, before)
            suggested = context
            state.suggestions.value = found
        }
    }

    private fun clearSuggestions() {
        suggested = null
        state.suggestions.value = emptyList()
    }

    /** Puts [word] in place of the word being typed, with a space after it. */
    fun pickSuggestion(word: String) {
        if (box.hasSelection || swiping.isSwiping) return
        if (swiping.swap(word)) return
        val context = TypingContext(box.before, box.after)
        if (!context.isWord) return
        feedback.key()
        onEdit()
        val typed = box.before.takeLast(context.partial.length)
        val addsSpace = box.after.firstOrNull()?.isWhitespace() != true
        val text = if (addsSpace) "$word " else word
        if (!box.replaceBefore(typed, text)) return updateSuggestions()
        note(text, deleting = typed)
        endsWithAutoSpace = addsSpace
        showPage(0)
    }

    private companion object {
        const val AFTER_WORD = ".,?!;:)"
        const val DELETE_REPEATS_AFTER = 400L
        const val DELETE_WORDS_AFTER = 1500L
        const val DELETE_EVERY = 80L

        /** Most texts have a letter this close to the cursor. */
        const val GLANCE = 20
        const val SUGGESTION_CONTEXT = 300
    }
}

/** Vibrates and clicks, as the phone's own settings allow. */
interface Feedback {
    /** Mochi lands on the keys, and once more when it bounces. */
    fun thud(isFirst: Boolean)

    /** For a key. */
    fun key()

    /** For the mic and other buttons. */
    fun button()
}
