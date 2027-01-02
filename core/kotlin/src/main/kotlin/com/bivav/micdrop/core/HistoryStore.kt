package com.bivav.micdrop.core

import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.UUID
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.builtins.ListSerializer

@Serializable
public data class DictationRecord(
    val id: String,
    /** Milliseconds since 1970, like every time here. */
    val createdAt: Long,
    val seconds: Double = 0.0,
    val raw: String? = null,
    val cleaned: String? = null,
    val status: Status = Status.RECORDING,
    val rawMode: Boolean = false,
    val mimeType: String,
    val lastError: String? = null,
    /** Until then someone is working on it (the keyboard or the app), and nobody else may. */
    val processingUntil: Long? = null,
) {
    public enum class Status { RECORDING, PENDING, TRANSCRIBE_FAILED, RAW_ONLY, DONE, EMPTY }

    public fun isLeased(now: Long): Boolean = processingUntil != null && processingUntil > now
}

/**
 * Keeps dictations (`records.json`) and their recordings (`audio/<id>.bin`) in [directory]. What is on disk is read
 * again on every call, so the app and the keyboard see each other's changes. They run in one process, and one lock
 * makes them take turns.
 */
public class HistoryStore(private val directory: File) {
    private val audio = File(directory, "audio")
    private val list = File(directory, "records.json")

    /** Also prunes, so History stays small even if the app is never opened. @throws IOException */
    public fun begin(mimeType: String, rawMode: Boolean, now: Long): DictationRecord = synchronized(lock) {
        audio.mkdirs()
        val record = DictationRecord(UUID.randomUUID().toString(), createdAt = now, rawMode = rawMode, mimeType = mimeType)
        audioFile(record.id).createNewFile()
        save(pruned(load(), MAX_ENTRIES - 1, now) + record)
        record
    }

    public fun audioFile(id: String): File = File(audio, "$id.bin")

    /**
     * Replaces a stored record. Does nothing when it is gone ([begin] is the only way to add one), so work still running
     * for a cancelled dictation can never bring it back. @throws IOException
     */
    public fun update(record: DictationRecord) {
        synchronized(lock) {
            val records = load()
            if (records.any { it.id == record.id }) save(records.map { if (it.id == record.id) record else it })
        }
    }

    /**
     * Takes the right to work on a record until [until], and returns it. Null when it is gone, already finished, or
     * someone else is working on it. @throws IOException
     */
    public fun lease(id: String, until: Long, now: Long): DictationRecord? = synchronized(lock) {
        val records = load()
        val record = records.find { it.id == id } ?: return null
        if (record.isLeased(now) || record.status == DictationRecord.Status.DONE || record.status == DictationRecord.Status.EMPTY) return null
        val leased = record.copy(processingUntil = until)
        save(records.map { if (it.id == id) leased else it })
        leased
    }

    /** Removes a record and its recording. @throws IOException */
    public fun delete(id: String) {
        synchronized(lock) {
            val records = load()
            if (records.any { it.id == id }) save(records.filter { it.id != id })
            audioFile(id).delete()
        }
    }

    /** [sound] goes in place of the recording, and is [mimeType]. Returns false when the record is gone. @throws IOException */
    public fun replaceAudio(id: String, sound: File, mimeType: String): Boolean = synchronized(lock) {
        val records = load()
        if (records.none { it.id == id }) return false
        Files.move(sound.toPath(), audioFile(id).toPath(), StandardCopyOption.REPLACE_EXISTING)
        save(records.map { if (it.id == id) it.copy(mimeType = mimeType) else it })
        true
    }

    public fun deleteAudio(id: String) {
        synchronized(lock) { audioFile(id).delete() }
    }

    /** Newest first. */
    public fun all(): List<DictationRecord> = synchronized(lock) {
        try {
            load()
        } catch (_: IOException) {
            emptyList()
        }.sortedByDescending { it.createdAt }
    }

    /**
     * Dictations to pick up again: waiting ones, and those whose recording stopped growing 10 s ago (the keyboard was
     * killed), the latter reported as waiting. Not those someone is working on.
     */
    public fun recoverable(now: Long): List<DictationRecord> = all().mapNotNull { record ->
        when {
            record.isLeased(now) -> null
            record.status == DictationRecord.Status.PENDING -> record
            record.status == DictationRecord.Status.RECORDING && now - lastAudioWrite(record) > STALE_AFTER ->
                record.copy(status = DictationRecord.Status.PENDING)
            else -> null
        }
    }

    private fun lastAudioWrite(record: DictationRecord): Long =
        audioFile(record.id).lastModified().takeIf { it > 0 } ?: record.createdAt

    /** Keeps the newest [MAX_ENTRIES], none older than 30 days, and their recordings. @throws IOException */
    public fun prune(now: Long) {
        synchronized(lock) {
            val records = load()
            val kept = pruned(records, MAX_ENTRIES, now)
            if (kept.size != records.size) save(kept)
        }
    }

    private fun pruned(records: List<DictationRecord>, limit: Int, now: Long): List<DictationRecord> {
        val kept = records.filter { it.createdAt >= now - MAX_AGE }.sortedByDescending { it.createdAt }.take(limit)
        for (record in records - kept.toSet()) audioFile(record.id).delete()
        return kept
    }

    /** Deletes every record, every recording, and any damaged list that was set aside. */
    public fun clear() {
        synchronized(lock) {
            directory.deleteRecursively()
            changed.update { it + 1 }
        }
    }

    /**
     * Empty when there is no list yet. When it can't be read this throws, so a change never overwrites it. A damaged one
     * is set aside, and History starts empty.
     */
    private fun load(): List<DictationRecord> {
        if (!list.exists()) return emptyList()
        val text = list.readText()
        return try {
            JsonFile.json.decodeFromString(records, text)
        } catch (_: SerializationException) {
            JsonFile.setAside(list)
            emptyList()
        }
    }

    private fun save(all: List<DictationRecord>) {
        directory.mkdirs()
        JsonFile.writeWhole(list, JsonFile.json.encodeToString(records, all))
        changed.update { it + 1 }
    }

    public companion object {
        public const val MAX_ENTRIES: Int = 200
        private const val MAX_AGE = 30L * 86_400_000
        private const val STALE_AFTER = 10_000L
        private val lock = Any()
        private val changed = MutableStateFlow(0)

        /** Another number after every change, whichever store made it: the keyboard has its own. */
        public val changes: StateFlow<Int> = changed.asStateFlow()
        private val records = ListSerializer(DictationRecord.serializer())
    }
}
