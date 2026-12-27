package com.bivav.micdrop.app

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.bivav.micdrop.core.DictationError
import com.bivav.micdrop.core.generated.Strings
import java.io.File
import java.io.IOException
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.withContext

/**
 * Whether OpenAI takes the saved key. A refusal is remembered with its reason (never the key), or setup would look done after a
 * restart. [ask] throws what is wrong with the key.
 */
class KeyCheck(private val file: File, private val io: CoroutineContext, private val ask: suspend () -> Unit) {
    class Message(val text: String, val isError: Boolean)

    var isChecking by mutableStateOf(false)
        private set
    private var refusal by mutableStateOf<DictationError?>(null)

    /** Why nothing can be dictated with the saved key. Null: as far as anyone knows, it works. */
    val problem: String? get() = refusal?.let(::message)

    /** Changes when another key is saved or it is deleted: an answer about the one before says nothing any more. */
    private var change = 0

    suspend fun read(hasKey: Boolean) {
        if (!hasKey) return remember(null)
        val name = withContext(io) { if (file.exists()) file.readText() else null }
        refusal = refusals[name]
    }

    /** Another key was saved. */
    suspend fun saved(): Message {
        val now = ++change
        isChecking = true
        val error = try {
            whatIsWrong()
        } finally {
            if (now == change) isChecking = false
        }
        if (now == change) remember(error?.takeIf { it in refusals.values })
        return if (error == null) Message(Strings.KeyEntry.works, isError = false) else Message(message(error), isError = true)
    }

    /** A refused key may work by now: credit was added, say. Without an answer it stays refused. */
    suspend fun checkAgain() {
        if (refusal == null || isChecking) return
        val now = change
        val error = whatIsWrong()
        if (now == change && (error == null || error in refusals.values)) remember(error)
    }

    suspend fun deleted() {
        change++
        isChecking = false
        remember(null)
    }

    private suspend fun whatIsWrong(): DictationError? = try {
        ask()
        null
    } catch (error: DictationError) {
        error
    }

    private suspend fun remember(new: DictationError?) {
        refusal = new
        val name = refusals.entries.find { it.value == new }?.key
        withContext(io) {
            try {
                if (name != null) file.writeText(name) else file.delete()
            } catch (_: IOException) {
                // The phone is full: it is asked again when a dictation fails.
            }
        }
    }

    fun message(error: DictationError): String = when (error) {
        DictationError.InvalidKey -> Strings.KeyEntry.rejected
        DictationError.NoCredit -> Strings.KeyEntry.noCredit
        DictationError.SpendLimit -> Strings.KeyEntry.spendLimit
        DictationError.NotAllowed -> Strings.KeyEntry.notAllowed
        DictationError.UnsupportedPlace -> Strings.KeyEntry.unsupportedPlace
        DictationError.Busy -> Strings.KeyEntry.busy
        DictationError.Offline -> Strings.KeyEntry.offline
        else -> Strings.KeyEntry.notChecked
    }

    private companion object {
        /** The iPhone's names for them. */
        val refusals = mapOf(
            "invalid" to DictationError.InvalidKey, "noCredit" to DictationError.NoCredit, "spendLimit" to DictationError.SpendLimit,
            "notAllowed" to DictationError.NotAllowed, "unsupportedPlace" to DictationError.UnsupportedPlace,
        )
    }
}
