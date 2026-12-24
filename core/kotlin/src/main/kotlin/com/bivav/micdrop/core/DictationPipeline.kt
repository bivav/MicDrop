package com.bivav.micdrop.core

import java.io.IOException

public sealed interface PipelineOutcome {
    public data class Insert(val text: String) : PipelineOutcome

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
     * only the cleanup failed, only the cleanup is done again.
     */
    public suspend fun process(id: String): PipelineOutcome {
        val audio = history.audioFile(id)
        val wait = OpenAIClient.transcriptionTimeout(audio.length())
        val leased = try {
            history.lease(id, until = until(wait), now = now())
        } catch (_: IOException) {
            null
        } ?: return PipelineOutcome.Nothing
        val storedRaw = leased.raw?.takeIf { leased.status == DictationRecord.Status.RAW_ONLY && !leased.rawMode && it.isNotEmpty() }
        var record = leased.copy(status = DictationRecord.Status.PENDING, lastError = null)
        save(record)

        val raw = storedRaw ?: try {
            client.transcribe(audio, record.mimeType)
        } catch (error: DictationError) {
            save(record.copy(status = DictationRecord.Status.TRANSCRIBE_FAILED, lastError = error.message, processingUntil = null))
            return PipelineOutcome.Failed(error)
        }
        if (raw.isEmpty()) {
            finish(record.copy(status = DictationRecord.Status.EMPTY, raw = null))
            return PipelineOutcome.Nothing
        }
        // "… in Nepali" at the end picks the script. The command itself is never typed.
        val command = LanguageCommand.parse(raw)
        if (record.rawMode) {
            finish(record.copy(status = DictationRecord.Status.DONE, raw = raw, cleaned = command.text))
            return PipelineOutcome.Insert(command.text)
        }

        // Writing it down can take most of the time allowed, so take more for the cleanup.
        record = record.copy(raw = raw, processingUntil = until(OpenAIClient.chatTimeout(command.text.characterCount)))
        save(record)
        val error = try {
            val cleaned = client.cleanup(command.text, settings.prompt(command.script))
            if (cleaned.isNotEmpty()) {
                finish(record.copy(status = DictationRecord.Status.DONE, cleaned = cleaned))
                return PipelineOutcome.Insert(cleaned)
            }
            DictationError.EmptyResponse
        } catch (error: DictationError) {
            error
        }
        save(record.copy(status = DictationRecord.Status.RAW_ONLY, lastError = error.message, processingUntil = null))
        return PipelineOutcome.Insert(command.text)
    }

    /**
     * Writes a transcript in another style, without listening again. No [level] means raw: as it was said, without asking
     * OpenAI. A custom prompt is left out on purpose. A language command at the end counts here too.
     * @throws DictationError
     */
    public suspend fun restyle(transcript: String, level: CleanupLevel?): String {
        val command = LanguageCommand.parse(transcript)
        if (level == null) return command.text
        val prompt = CleanupPrompt.prompt(level, command.script ?: OutputScript.ROMANIZED)
        return client.cleanup(command.text, prompt).ifEmpty { throw DictationError.EmptyResponse }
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
