package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.DictationError
import com.bivav.micdrop.core.EditHistory
import com.bivav.micdrop.core.OpenAIClient
import com.bivav.micdrop.core.SpokenOrder
import com.bivav.micdrop.core.TypedRun
import com.bivav.micdrop.core.generated.Strings
import java.util.UUID

/** "Mic drop, translate this into English": carries it out on all of the text in the box. The rules are in `shared/features/orders.md`. */
class Orders(private val box: TextBox, private val typing: Typing, private val undoing: Undoing, private val client: OpenAIClient) {
    sealed interface End {
        /** All that is in the box now. */
        data class Written(val text: String) : End

        /** Undo or Redo. */
        data object Done : End

        /** Nothing changed, and why. */
        data class Refused(val why: String) : End

        /** The user went away meanwhile. */
        data object Left : End

        /** It was an ordinary sentence. */
        data object NoOrder : End
    }

    /** [said]: the whole sentence, with "mic drop". [isStill]: the box it is about is still there, and the keyboard open. */
    suspend fun carryOut(said: String, settings: AppSettings, isStill: () -> Boolean): End {
        if (!isStill()) return End.Left
        if (box.hasSelection) return End.Refused(Strings.Message.deselectFirst)
        typing.stopDeleting() // still held, it would delete what is being changed
        when (SpokenOrder.known(said)) {
            SpokenOrder.Known.UNDO -> return step(isBack = true)
            SpokenOrder.Known.REDO -> return step(isBack = false)
            SpokenOrder.Known.NOTHING -> return End.Refused(Strings.Message.orderEmpty)
            null -> Unit
        }
        // An address or a code is nothing to rewrite, and is never sent.
        if (!box.kind.holdsWriting) return End.Refused(Strings.Message.orderNotHere)
        val message = box.message()
        val original = TypedRun(message.text)
        val result = try {
            client.carryOut(said, original.core, settings.writesIn, settings.names)
        } catch (error: DictationError) {
            return if (isStill()) End.Refused(error.withoutHistory) else End.Left
        }
        if (!isStill()) return End.Left
        return when (result.place) {
            SpokenOrder.Place.UNDO -> step(isBack = true)
            SpokenOrder.Place.REDO -> step(isBack = false)
            SpokenOrder.Place.NO_TEXT -> End.Refused(Strings.Message.nothingToChange)
            SpokenOrder.Place.CANNOT -> End.Refused(Strings.Message.orderCannot)
            SpokenOrder.Place.DICTATION -> End.NoOrder
            SpokenOrder.Place.REPLACE -> when {
                result.text == original.core -> End.Refused(Strings.Message.looksGood)
                box.hasSelection || box.message() != message ||
                    !box.replaceMessage(message.text, message.beforeCursor, original.replacement(result.text), EditHistory.Kind.Whole(UUID.randomUUID().toString())) ->
                    End.Refused(Strings.Message.changedCannotReplace)
                else -> {
                    typing.resetRun() // what they typed is learned as they typed it
                    typing.updateCanRewrite()
                    End.Written(result.text)
                }
            }
        }
    }

    private fun step(isBack: Boolean): End =
        if (undoing.step(isBack)) End.Done else End.Refused(if (isBack) Strings.Message.nothingToUndo else Strings.Message.nothingToRedo)
}
