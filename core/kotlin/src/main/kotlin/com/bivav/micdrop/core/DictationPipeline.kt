package com.bivav.micdrop.core

import java.io.IOException

public sealed interface PipelineOutcome {
    public data class Insert(val text: String) : PipelineOutcome

    /** "Mic drop, …", and what was said before it. It isn't written, and carried out by whoever has the box it is about. */
    public data class Order(val call: Trigger.Call) : PipelineOutcome

    /** Nothing was said, or someone else is working on it. */
    public data object Nothing : PipelineOutcome
    public data class Failed(val error: DictationError) : PipelineOutcome
}

/** Turns a stored recording into a message: writes it down, then cleans it up. */
public class DictationPipeline(
    private val client: OpenAIClient,
    private val history: HistoryStore,
    private val settings: AppSettings,
    private val now: () -> Long = System::currentTimeMillis,
) {
    /**
     * Can be called again after a failure. Does nothing for a finished record, or one someone else is working on. When
     * only the cleanup failed, only the cleanup is done again. [heard]: what was heard while it was said, so the recording
     * isn't sent as well. [takesOrders]: there is a box that an order can be about. Without one, or when it is processed
     * again, it is written like everything else that was said. [isCalled]: "mic drop" was all that was said right before this,
     * so this is the order.
     */
    public suspend fun process(id: String, heard: String? = null, takesOrders: Boolean = false, isCalled: Boolean = false): PipelineOutcome {
        val audio = history.audioFile(id)
        val wait = OpenAIClient.transcriptionTimeout(audio.length())
        val leased = try {
            history.lease(id, until = until(wait), now = now())
        } catch (_: IOException) {
            null
        } ?: return PipelineOutcome.Nothing
        val storedRaw = leased.raw?.takeIf { leased.status == DictationRecord.Status.RAW_ONLY && it.isNotEmpty() }
        var record = leased.copy(status = DictationRecord.Status.PENDING, lastError = null)
        save(record)

        val raw = storedRaw ?: heard?.ifEmpty { null } ?: try {
            client.transcribe(audio, record.mimeType, (if (takesOrders) Trigger.HINTS else emptyList()) + settings.names, settings.languages)
        } catch (error: DictationError) {
            save(record.copy(status = DictationRecord.Status.TRANSCRIBE_FAILED, lastError = error.message, processingUntil = null))
            return PipelineOutcome.Failed(error)
        }
        if (raw.isEmpty()) {
            finish(record.copy(status = DictationRecord.Status.EMPTY, raw = null))
            return PipelineOutcome.Nothing
        }
        val call = if (takesOrders) Trigger.call(raw) ?: if (isCalled) Trigger.Call.after(raw) else null else null
        if (call != null) {
            // Only its words, for as long as it isn't carried out.
            save(record.copy(status = DictationRecord.Status.RAW_ONLY, raw = raw, processingUntil = null))
            return PipelineOutcome.Order(call)
        }
        // "… in Nepali" at the end picks the script. The command itself is never typed.
        val command = LanguageCommand.parse(raw)
        if (record.rawMode && settings.script(command.script) !is OutputScript.Always) {
            record = record.copy(raw = raw)
            if (command.needsSpelling) {
                record = record.copy(processingUntil = until(OpenAIClient.chatTimeout(command.text.characterCount)))
                save(record)
            }
            val said = client.asSaid(command, settings.names)
            finish(record.copy(status = DictationRecord.Status.DONE, cleaned = said))
            return PipelineOutcome.Insert(said)
        }

        // Writing it down can take most of the time allowed, so take more for the cleanup.
        record = record.copy(raw = raw, processingUntil = until(OpenAIClient.chatTimeout(command.text.characterCount)))
        save(record)
        val error = try {
            val answer = client.cleanup(command.text, settings.prompt(command.script, record.rawMode))
            val cleaned = if (record.rawMode) RawText.write(answer) else answer
            if (cleaned.isNotEmpty()) {
                finish(record.copy(status = DictationRecord.Status.DONE, cleaned = cleaned))
                return PipelineOutcome.Insert(cleaned)
            }
            DictationError.EmptyResponse
        } catch (error: DictationError) {
            error
        }
        save(record.copy(status = DictationRecord.Status.RAW_ONLY, lastError = error.message, processingUntil = null))
        return PipelineOutcome.Insert(command.asSaid)
    }

    /** Words that were said before an order, as they are written in the box. When they can't be cleaned up, as they were said. */
    public suspend fun written(said: String, isRaw: Boolean): String {
        val command = LanguageCommand.parse(said)
        if (isRaw && settings.script(command.script) !is OutputScript.Always) return client.asSaid(command, settings.names)
        return try {
            client.cleanup(command.text, settings.prompt(command.script, isRaw)).ifEmpty { null }
        } catch (_: DictationError) {
            null
        }?.let { if (isRaw) RawText.write(it) else it } ?: command.asSaid
    }

    private fun until(seconds: Long) = now() + (seconds + OpenAIClient.LEASE_MARGIN) * 1000

    private fun finish(record: DictationRecord) {
        save(record.copy(processingUntil = null))
        history.deleteAudio(record.id)
    }

    /** A message that is ready is typed even when History can't be written. */
    private fun save(record: DictationRecord) {
        try {
            history.update(record)
        } catch (_: IOException) {
            // The storage is full. The record stays as it was.
        }
    }
}
