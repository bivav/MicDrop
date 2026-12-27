package com.bivav.micdrop.core

import com.bivav.micdrop.core.DictationRecord.Status
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class HistoryStoreTest {
    private val folder = temporaryFolder()
    private val store = HistoryStore(folder)
    private val now = 1_800_000_000_000
    private val day = 86_400_000L

    /** The recording was last written to when the record was made, like a real one. */
    private fun record(secondsAgo: Long, status: Status = Status.DONE): DictationRecord {
        val made = now - secondsAgo * 1000
        val record = store.begin("audio/ogg", rawMode = false, now = made).copy(status = status)
        store.update(record)
        store.audioFile(record.id).setLastModified(made)
        return record
    }

    private fun ids() = store.all().map { it.id }

    @Test fun aNewDictationHasARecordAndARecording() {
        val record = store.begin("audio/ogg", rawMode = true, now = now)
        assertEquals(Status.RECORDING, record.status)
        assertTrue(record.rawMode && store.audioFile(record.id).exists())
        assertEquals(listOf(record), HistoryStore(folder).all())
    }

    @Test fun newestFirst() {
        val old = record(100)
        val new = record(10)
        val middle = record(50)
        assertEquals(listOf(new.id, middle.id, old.id), ids())
    }

    /** The keyboard can be used for months without the app being opened. */
    @Test fun aNewDictationClearsOldOnes() {
        val old = record(31 * day / 1000)
        val recent = record(day / 1000)
        val new = store.begin("audio/ogg", rawMode = false, now = now)
        assertEquals(listOf(new.id, recent.id), ids())
        assertFalse(store.audioFile(old.id).exists())
    }

    @Test fun onlyTheNewest200AreKept() {
        val all = (0 until 203).map { record((203L - it) * 60) }
        store.prune(now)
        assertEquals(all.takeLast(200).map { it.id }.reversed(), ids())
        assertFalse(store.audioFile(all[2].id).exists())
        assertTrue(store.audioFile(all[3].id).exists())
    }

    @Test fun picksUpWaitingAndAbandonedDictations() {
        val abandoned = record(11, Status.RECORDING)
        record(2, Status.RECORDING)
        val waiting = record(5, Status.PENDING)
        record(500)
        // Began long ago, but still being recorded.
        val live = record(60, Status.RECORDING)
        store.audioFile(live.id).setLastModified(now - 2000)
        val withoutAudio = record(60, Status.RECORDING)
        store.deleteAudio(withoutAudio.id)
        val found = store.recoverable(now)
        assertEquals(setOf(abandoned.id, waiting.id, withoutAudio.id), found.map { it.id }.toSet())
        assertTrue(found.all { it.status == Status.PENDING })
    }

    @Test fun onlyOneCanWorkOnADictation() {
        val id = record(5, Status.PENDING).id
        assertEquals(now + 30_000, store.lease(id, until = now + 30_000, now = now)?.processingUntil)
        assertTrue(store.recoverable(now).isEmpty())
        assertNull(store.lease(id, until = now + 40_000, now = now + 10_000))
        assertEquals(listOf(id), store.recoverable(now + 31_000).map { it.id })
        assertNotNull(store.lease(id, until = now + 61_000, now = now + 31_000))
        assertNull(store.lease("nobody", until = now, now = now))
        for (status in listOf(Status.DONE, Status.EMPTY)) assertNull(store.lease(record(5, status).id, until = now + 1, now = now))
    }

    @Test fun aDeletedDictationStaysDeleted() {
        val kept = record(5)
        val gone = record(4)
        repeat(2) { store.delete(gone.id) }
        store.update(gone.copy(status = Status.PENDING))
        assertEquals(listOf(kept.id), ids())
        assertFalse(store.audioFile(gone.id).exists())
        assertTrue(store.audioFile(kept.id).exists())
    }

    private fun note(age: Long, status: Status): DictationRecord {
        val sound = File(folder.parentFile, "note-${System.nanoTime()}.opus").apply { writeText("OggS") }
        val record = store.addVoiceNote(sound, "audio/ogg", 42.0, now - age)
        assertTrue(sound.delete(), "The other app's file stays")
        return record.copy(status = status).also(store::update)
    }

    @Test fun aVoiceNoteIsCopiedAndWaits() {
        val record = note(0, Status.PENDING)
        assertEquals("OggS", store.audioFile(record.id).readText())
        assertTrue(record.isVoiceNote && record.seconds == 42.0)
        assertEquals(listOf(record.id), store.recoverable(now).map { it.id })
        assertFailsWith<IOException> { store.addVoiceNote(File(folder, "nothing"), "audio/ogg", 1.0, now) }
        assertEquals(1, store.all().size)
    }

    /** With History off. */
    @Test fun readVoiceNotesGoAndTheOthersStay() {
        note(3_600_000, Status.DONE)
        note(3_600_000, Status.EMPTY)
        val stay = listOf(note(3_600_000, Status.TRANSCRIBE_FAILED), note(3_599_000, Status.DONE), record(3600))
        store.deleteReadVoiceNotes(now)
        assertEquals(stay.map { it.id }.toSet(), ids().toSet())
    }

    /** Above the keys, the oldest first. */
    @Test fun aVoiceNoteIsThereToBeReadUntilItIsClosed() {
        val first = note(60_000, Status.DONE)
        val second = note(0, Status.PENDING)
        note(601_000, Status.DONE)
        record(5)
        assertEquals(listOf(first.id, second.id), store.unreadVoiceNotes(now).map { it.id })
        store.markRead(setOf(second.id))
        store.update(second.copy(status = Status.DONE)) // it was being written down meanwhile
        assertEquals(listOf(first.id), store.unreadVoiceNotes(now).map { it.id })
        assertEquals(Status.DONE, store.all().first { it.id == second.id }.status)
    }

    @Test fun clearLeavesNothing() {
        val record = record(5)
        File(folder, "records.damaged-1.json").writeText("old")
        store.clear()
        assertFalse(folder.exists())
        store.update(record)
        assertTrue(store.all().isEmpty())
        store.begin("audio/ogg", rawMode = false, now = now)
        assertEquals(1, store.all().size)
    }

    @Test fun aDamagedListIsSetAside() {
        File(folder, "records.json").writeText("{not json")
        val record = store.begin("audio/ogg", rawMode = false, now = now)
        assertEquals(listOf(record.id), ids())
        assertEquals("{not json", folder.listFiles()!!.single { it.name.startsWith("records.damaged-") }.readText())
    }

    @Test fun aListThatCannotBeReadIsLeftAlone() {
        val list = File(folder, "records.json").apply { mkdir() }
        assertFailsWith<IOException> { store.begin("audio/ogg", rawMode = false, now = now) }
        assertTrue(list.isDirectory && store.all().isEmpty())
    }

    /** An app that was put back to an older version must still read the list. */
    @Test fun readsAListWithFieldsItDoesNotKnow() {
        File(folder, "records.json").writeText("""[{"id":"a","createdAt":5,"mimeType":"audio/ogg","mood":"fine"}]""")
        assertEquals(listOf("a"), ids())
    }

    @Test fun manyThreadsLoseNothing() {
        val ids = (1L..40).map { record(it, Status.PENDING).id }
        val pool = Executors.newFixedThreadPool(8)
        for (id in ids) pool.execute {
            val own = HistoryStore(folder)
            own.update(own.all().first { it.id == id }.copy(status = Status.DONE, cleaned = id))
        }
        pool.shutdown()
        assertTrue(pool.awaitTermination(20, TimeUnit.SECONDS))
        assertEquals(40, store.all().count { it.status == Status.DONE && it.cleaned == it.id })
    }
}
