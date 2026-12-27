package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.DictationError
import com.bivav.micdrop.core.EditHistory
import com.bivav.micdrop.core.MessageToFix
import com.bivav.micdrop.core.OpenAIClient
import com.bivav.micdrop.core.ProofreadPrompt
import com.bivav.micdrop.core.TypedRun
import com.bivav.micdrop.core.generated.Strings
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/** Fix: corrects the spelling, grammar and punctuation of the whole message in place. Undo takes it back as one step. */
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
        if (!status.canFix) return
        if (box.hasSelection) return show(Strings.Message.deselectFirst, Dictation.SHORT)
        val message = box.message()
        if (!MessageToFix.isWorthFixing(message.text)) return show(Strings.Message.nothingToFix, Dictation.SHORT)
        val original = TypedRun(message.text)
        val target = box.id
        status = status.copy(isFixing = true)
        job = scope.launch {
            val fixed = try {
                client.proofread(original.core).trim()
            } catch (error: DictationError) {
                return@launch end(error.withoutHistory, Dictation.LONG)
            }
            when {
                fixed == original.core -> end(Strings.Message.looksGood)
                !ProofreadPrompt.isPlausible(original.core, fixed) -> end(Strings.Message.cannotFix)
                box.id != target || box.hasSelection || box.message() != message -> end(Strings.Message.changedCannotFix)
                else -> replace(message, original.replacement(fixed))
            }
        }
    }

    private fun replace(message: MessageToFix.Message, new: String) {
        // Only words typed by hand are learned, so the run is kept only when it is the whole message.
        val isHandTyped = typing.run.text == message.text
        if (!box.replaceMessage(message.text, message.beforeCursor, new, EditHistory.Kind.Whole(UUID.randomUUID().toString()))) {
            return end(Strings.Message.changedCannotFix)
        }
        status = status.copy(isFixing = false)
        typing.setRun(if (isHandTyped) new else "")
        typing.updateSuggestions()
        typing.updateCapitals()
    }

    /** The text stays as it is. */
    fun cancel() {
        job?.cancel()
        if (status.isFixing) status = status.copy(isFixing = false)
    }

    private fun end(text: String, time: Long = Dictation.SHORT) {
        cancel()
        show(text, time)
    }
}
