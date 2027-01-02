package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.DictationError
import com.bivav.micdrop.core.DictationPipeline
import com.bivav.micdrop.core.EditHistory
import com.bivav.micdrop.core.OpenAIClient
import com.bivav.micdrop.core.SpokenOrder
import com.bivav.micdrop.core.Trigger
import com.bivav.micdrop.core.TypedRun
import com.bivav.micdrop.core.TypingRules
import com.bivav.micdrop.core.generated.Strings
import java.util.UUID

/** "Mic drop, translate this into English": carries it out on the text in the box. The rules are in `shared/features/orders.md`. */
class Orders(
    private val box: TextBox,
    private val typing: Typing,
    private val undoing: Undoing,
    private val client: OpenAIClient,
    private val clipboard: PhoneClipboard,
) {
    /** `typed`: the words before the order, which are in the box now. */
    sealed interface End {
        /** This was written into the box. [isPart]: of a very long text, only the end was read. */
        data class Written(val text: String, val isPart: Boolean) : End

        /** An answer to a question. It was copied, and the text stays. */
        data class Answered(val text: String) : End

        /** Something was undone, or done again. */
        data class Done(val typed: String = "") : End

        /** Nothing changed, and why. */
        data class Refused(val why: String, val typed: String = "") : End

        /** "Mic drop" was all that was said: the order comes next. */
        data object Called : End

        /** It couldn't be asked. Its words stay in History, as those of a dictation. */
        data class Failed(val why: String) : End

        /** The user went away meanwhile. */
        data object Left : End

        /** It was an ordinary sentence. */
        data object NoOrder : End
    }

    /**
     * [isRaw]: words before the order are written as they were said. [isTyped]: they are in the box already. [isStill]: the
     * box it is about is still there, and the keyboard open.
     */
    suspend fun carryOut(
        call: Trigger.Call, writer: DictationPipeline, settings: AppSettings, isRaw: Boolean, isTyped: Boolean, isStill: () -> Boolean,
    ): End {
        if (!isStill()) return End.Left
        typing.stopDeleting() // still held, it would delete what is being changed
        val known = SpokenOrder.known(call.sentence)
        val hasNew = call.before.isNotEmpty() && !isTyped
        if (known == SpokenOrder.Known.NOTHING) return End.Called
        // What they just said isn't in the box yet. It is in History.
        if (known == SpokenOrder.Known.UNDO) return if (hasNew) End.Done() else step(isBack = true)
        if (known == SpokenOrder.Known.REDO && !hasNew) return step(isBack = false)
        val before = if (call.before.isEmpty()) "" else writer.written(call.before, isRaw)
        if (!isStill()) return End.Left
        val new = if (isTyped) "" else before
        if (known == SpokenOrder.Known.REDO) return redo(new)
        // An address or a code is nothing to rewrite, and is never sent.
        if (!box.kind.holdsWriting) return End.Refused(Strings.Message.orderNotHere, type(new))
        val found = box.find(LONGEST) ?: return End.Refused(Strings.Message.orderPicked, type(new))
        val text = found.message.text
        // Words said over a selection take its place, as a dictation does.
        val all = TypedRun(
            when {
                new.isEmpty() -> text
                found.isPicked -> new
                else -> found.message.with(TypingRules.textToInsert(new, box.before))
            },
        )
        val result = try {
            client.carryOut(call.sentence, all.core, before, found.message.isWhole, settings.writesIn, settings.names)
        } catch (error: DictationError) {
            if (!isStill()) return End.Left
            type(new)
            return End.Failed(error.withoutHistory)
        }
        if (!isStill()) return End.Left
        val written = when (result.place) {
            SpokenOrder.Place.REPLACE -> all.replacement(result.text)
            SpokenOrder.Place.ADD -> if (all.core.isEmpty()) result.text else all.text.trimEnd() + "\n\n" + result.text
            SpokenOrder.Place.CLEAR -> ""
            SpokenOrder.Place.ANSWER -> {
                clipboard.copy(result.text)
                type(new)
                return End.Answered(result.text)
            }
            SpokenOrder.Place.UNDO -> return if (hasNew) End.Done() else step(isBack = true)
            SpokenOrder.Place.REDO -> return redo(new)
            SpokenOrder.Place.NO_TEXT -> return End.Refused(Strings.Message.nothingToChange, type(new))
            SpokenOrder.Place.CANNOT -> return End.Refused(Strings.Message.orderCannot, type(new))
            SpokenOrder.Place.DICTATION -> return End.NoOrder
        }
        if (written.isEmpty() && text.isEmpty()) return if (hasNew) End.Done() else End.Refused(Strings.Message.nothingToChange)
        if (written == text) return End.Refused(Strings.Message.looksGood, type(new))
        if (!box.replace(found, written, LONGEST, step())) return End.Refused(Strings.Message.changedCannotReplace)
        typing.resetRun() // what they typed is learned as they typed it
        typing.updateCanRewrite()
        return End.Written(result.text, isPart = !found.message.isWhole)
    }

    private fun step() = EditHistory.Kind.Whole(UUID.randomUUID().toString())

    /** The words before an order that wrote nothing: they go in as every dictation. Gives them back. */
    private fun type(text: String): String {
        if (text.isEmpty()) return ""
        box.insert(TypingRules.textToInsert(text, box.before), step())
        typing.resetRun() // it wasn't typed by hand
        typing.updateCanRewrite()
        return text
    }

    private fun step(isBack: Boolean): End =
        if (undoing.step(isBack)) End.Done() else End.Refused(if (isBack) Strings.Message.nothingToUndo else Strings.Message.nothingToRedo)

    /** Redo, and then the words that were said before it: after those there would be nothing to do again. */
    private fun redo(new: String): End = when (val end = step(isBack = false)) {
        is End.Refused -> End.Refused(end.why, type(new))
        else -> End.Done(type(new))
    }

    private companion object {
        /** How much of a long text an order takes, in letters. */
        const val LONGEST = 10_000
    }
}
