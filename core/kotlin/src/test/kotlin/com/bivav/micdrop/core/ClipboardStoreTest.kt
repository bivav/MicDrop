package com.bivav.micdrop.core

import java.io.File
import java.io.IOException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class ClipboardStoreTest {
    private val folder = temporaryFolder()
    private val file = File(folder, "clips.json")

    /** Another one each time, as the app and the keyboard have. */
    private val store get() = ClipboardStore(folder)
    private val now = 1_800_000_000_000
    private fun texts(clips: List<Clip>) = clips.map { it.text }

    @Test fun anotherStoreSeesIt() {
        store.take("one", "1", now)
        val id = store.list(now).recent.single().id
        store.change(now) { it.withFavourite(id, true, now) }
        assertEquals(listOf("one"), texts(store.list(now).favourites))
        assertTrue(store.list(now).recent.isEmpty())
    }

    /** What was deleted is still on the clipboard when the keyboard opens again. */
    @Test fun eachCopyIsTakenOnce() {
        assertTrue(store.isNew("7"))
        store.take("secret", "7", now)
        assertFalse(store.isNew("7"))
        store.change(now) { it.without(it.recent.single().id) }
        store.take("secret", "7", now)
        assertTrue(store.list(now).clips.isEmpty())
        store.take("secret", "8", now)
        assertEquals(listOf("secret"), texts(store.list(now).recent))
    }

    /** A picture, or something secret: nothing is kept, and it isn't looked at again. */
    @Test fun whatIsSkippedIsSeenToo() {
        store.take(null, "3", now)
        assertFalse(store.isNew("3"))
        assertTrue(store.list(now).clips.isEmpty())
    }

    @Test fun oldOnesAreGoneFromTheDiskToo() {
        store.take("old one", "1", now)
        val later = now + 31L * 86_400_000
        assertTrue(store.list(later).clips.isEmpty())
        store.take("new one", "2", later)
        assertFalse("old one" in file.readText())
    }

    @Test fun aDamagedFileIsNotTheEnd() {
        store.take("one", "1", now)
        file.writeText("nonsense")
        assertTrue(store.list(now).clips.isEmpty())
        store.take("two", "2", now)
        assertEquals(listOf("two"), texts(store.list(now).recent))
    }

    private fun setAside() = folder.listFiles()!!.filter { it.name.startsWith("clips.damaged-") }

    /** The favourites may still be in it. */
    @Test fun aDamagedFileIsSetAsideNotWrittenOver() {
        file.writeText("{\"list\": my address")
        store.take("two", "2", now)
        assertEquals(listOf("{\"list\": my address"), setAside().map { it.readText() })
        assertEquals(listOf("two"), texts(store.list(now).recent))
    }

    /** Nothing that was copied stays longer than it says. */
    @Test fun whatWasSetAsideGoesWithTheClearingOrAfterThirtyDays() {
        assertFalse(store.canClear(now))
        file.writeText("nonsense")
        store.take(null, "1", now)
        assertTrue(store.canClear(now) && store.list(now).clips.isEmpty())
        store.take("two", "2", now)
        store.clear(now)
        assertTrue(setAside().isEmpty() && store.list(now).clips.isEmpty())
        assertFalse(store.canClear(now))

        file.writeText("nonsense")
        file.setLastModified(now)
        store.take("three", "3", now + 29L * 86_400_000)
        assertEquals(1, setAside().size)
        store.take("four", "4", now + 31L * 86_400_000)
        assertTrue(setAside().isEmpty())
    }

    /** It may be fine the next time, so it isn't written over. */
    @Test fun aFileThatCannotBeReadIsLeftAlone() {
        file.mkdir()
        assertFailsWith<IOException> { store.take("one", "1", now) }
        assertFailsWith<IOException> { store.change(now) { it.cleared() } }
        assertTrue(file.isDirectory)
        assertTrue(store.list(now).clips.isEmpty())
    }

    /** Files from before there were names. */
    @Test fun olderFilesAreRead() {
        file.writeText("""{"list":{"clips":[{"id":"1","text":"one","copiedAt":$now,"favouriteSince":$now}]},"seen":"1"}""")
        assertEquals(listOf("one" to null), store.list(now).favourites.map { it.text to it.name })
        store.change(now) { it.withName("1", "Number", now) }
        assertEquals(listOf("Number"), store.list(now).favourites.map { it.name })
    }

    /** é can be written in two ways, which look the same. */
    @Test fun whatWasCopiedStaysAsItWasWritten() {
        store.take("caf\u00e9", "1", now)
        store.take("cafe\u0301", "2", now + 1)
        assertEquals(listOf("cafe\u0301", "caf\u00e9"), texts(store.list(now).recent))
    }
}
