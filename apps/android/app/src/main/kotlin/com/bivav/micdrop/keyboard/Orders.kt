package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.DictationError
import com.bivav.micdrop.core.EditHistory
import com.bivav.micdrop.core.MessageToFix
import com.bivav.micdrop.core.OpenAIClient
import com.bivav.micdrop.core.SavedText
import com.bivav.micdrop.core.SpokenOrder
import com.bivav.micdrop.core.TypedRun
import com.bivav.micdrop.core.generated.Strings
import java.util.UUID

/**
 * "Mic drop, translate this into English": carries it out on all of the text in the box. "Mic drop, enter my home address" types one
 * of the favourites of [clips]. The rules are in `shared/features/orders.md`.
 */
class Orders(private val box: TextBox, private val typing: Typing, private val undoing: Undoing, private val clips: Clips, private val client: OpenAIClient) {
    sealed interface End {
        /** All that is in the box now. */
        data class Written(val text: String) : End

        /** Undo or Redo, or a saved text was typed. */
        data object Done : End

        /** Nothing changed, and why. */
        data class Refused(val why: String) : End

        /** More than one favourite could be meant, or one that nothing says what it is. The one that is picked is called [name]. */
        data class Unclear(val name: String?) : End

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
        val saved = clips.saved()
        if (!isStill()) return End.Left
        SpokenOrder.saved(said, saved)?.let { return type(it) }
        // An address or a code is nothing to rewrite, and is never sent.
        val holdsWriting = box.kind.holdsWriting
        if (!holdsWriting && saved.isEmpty()) return End.Refused(Strings.Message.orderNotHere)
        val message = if (holdsWriting) box.message() else MessageToFix.Message("", 0)
        val original = TypedRun(message.text)
        val result = try {
            client.carryOut(said, original.core, settings.writesIn, settings.names, SavedText.labels(saved))
        } catch (error: DictationError) {
            return if (isStill()) End.Refused(error.withoutHistory) else End.Left
        }
        if (!isStill()) return End.Left
        if (!holdsWriting && result.place !in anywhere) return End.Refused(Strings.Message.orderNotHere)
        return when (result.place) {
            SpokenOrder.Place.SAVED -> type(SpokenOrder.savedCalled(result.text, said, saved))
            SpokenOrder.Place.NOT_SAVED -> if (saved.any { it.isUnknown }) End.Unclear(SpokenOrder.savedName(said)) else End.Refused(Strings.Message.notSaved)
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

    /** Exactly as it is, as a tap on its card types it, with a space before it where a dictation has one. */
    private fun type(found: SpokenOrder.Found?): End = when {
        found is SpokenOrder.Found.Several -> End.Unclear(found.name)
        found !is SpokenOrder.Found.One -> End.Refused(Strings.Message.notSaved)
        box.hasSelection -> End.Refused(Strings.Message.deselectFirst) // it would take its place
        else -> {
            typing.paste(found.clip.text, isSaid = true)
            End.Done
        }
    }

    /** The clipboard opens, and the user picks. */
    fun ask(unclear: End.Unclear) = clips.ask(unclear.name)

    private fun step(isBack: Boolean): End =
        if (undoing.step(isBack)) End.Done else End.Refused(if (isBack) Strings.Message.nothingToUndo else Strings.Message.nothingToRedo)

    private companion object {
        /** What is done in a box that holds no writing, too. */
        val anywhere = setOf(SpokenOrder.Place.SAVED, SpokenOrder.Place.NOT_SAVED, SpokenOrder.Place.UNDO, SpokenOrder.Place.REDO)
    }
}
