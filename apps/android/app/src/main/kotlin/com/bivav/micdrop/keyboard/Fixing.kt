package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.DictationError
import com.bivav.micdrop.core.MessageToFix
import com.bivav.micdrop.core.OpenAIClient
import com.bivav.micdrop.core.ProofreadPrompt
import com.bivav.micdrop.core.TypedRun
import com.bivav.micdrop.core.generated.Strings
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/** Fix: corrects the spelling, grammar and punctuation of the whole message in place. And Undo, which takes it back. */
class Fixing(
    private val box: TextBox,
    private val state: KeyboardState,
    private val typing: Typing,
    private val client: OpenAIClient,
    private val scope: CoroutineScope,
    private val show: (text: String, time: Long) -> Unit,
) {
    private var job: Job? = null
    private var status
        get() = state.status.value
        set(value) { state.status.value = value }

    fun fix() {
        if (!status.canFix || status.mic != Mic.Idle || status.restyle?.pending != null) return
        if (box.hasSelection) return show(Strings.Message.deselectFirst, Dictation.SHORT)
        val message = box.message()
        if (!MessageToFix.isWorthFixing(message.text)) return show(Strings.Message.nothingToFix, Dictation.SHORT)
        val original = TypedRun(message.text)
        val target = box.id
        status = status.copy(fix = Fix.Fixing, canFix = false)
        job = scope.launch {
            val fixed = try {
                client.proofread(original.core).trim()
            } catch (error: DictationError) {
                return@launch end(errorText(error), Dictation.LONG)
            }
            when {
                fixed == original.core -> end(Strings.Message.looksGood, 1500)
                !ProofreadPrompt.isPlausible(original.core, fixed) -> end(Strings.Message.cannotFix, Dictation.SHORT)
                box.id != target || box.hasSelection || box.message() != message -> end(Strings.Message.changedCannotFix, Dictation.SHORT)
                else -> replace(message, original.replacement(fixed))
            }
        }
    }

    private fun replace(message: MessageToFix.Message, new: String) {
        // Only words typed by hand are learned, so the run is kept only when it is the whole message.
        val isHandTyped = typing.run.text == message.text
        // Everything before the first difference stays: mentions and formatting there survive.
        val kept = minOf(MessageToFix.edit(message.text, new).kept.length, message.beforeCursor)
        val old = message.text
        if (!box.replaceAround(old.substring(kept, message.beforeCursor), old.substring(message.beforeCursor), new.substring(kept))) {
            return end(Strings.Message.changedCannotFix, Dictation.SHORT)
        }
        typing.setRun(if (isHandTyped) new else "")
        status = status.copy(fix = Fix.Undo(old, new, box.place))
        typing.updateCapitals()
    }

    /** Puts back exactly what was there. */
    fun undo() {
        val done = status.fix as? Fix.Undo ?: return
        val wasHandTyped = typing.run.text == done.fixed
        val edit = MessageToFix.edit(done.fixed, done.original)
        val now = box.message()
        val isThere = !box.hasSelection && now.text.take(now.beforeCursor).endsWith(done.fixed.takeLast(MessageToFix.MAX_LENGTH / 2))
        if (!isThere || !box.replaceBefore(edit.deleted, edit.inserted)) return end(Strings.Message.changedCannotUndo, Dictation.SHORT)
        typing.setRun(if (wasHandTyped) done.original else "")
        cancel()
        typing.updateSuggestions()
        typing.updateCapitals()
    }

    /** Something else changed the text or the cursor: what Undo would take back may no longer be there. */
    fun textChanged() {
        val undo = status.fix as? Fix.Undo ?: return
        if (undo.place != box.place) cancel()
    }

    /** The text stays as it is. */
    fun cancel() {
        job?.cancel()
        if (status.fix != null) status = status.copy(fix = null)
        typing.updateCanFix()
    }

    private fun end(text: String, time: Long) {
        cancel()
        show(text, time)
    }

    /** Without "saved to History": nothing was. */
    private fun errorText(error: DictationError): String = when (error) {
        DictationError.Offline -> Strings.Message.offline
        DictationError.Timeout -> Strings.Message.slow
        is DictationError.Server -> Strings.Message.error
        DictationError.NoCredit -> Strings.Message.noCredit
        DictationError.SpendLimit -> Strings.Message.spendLimit
        DictationError.Busy -> Strings.Message.busy
        else -> error.message
    }
}
