package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.Clip
import com.bivav.micdrop.core.ClipboardStore
import com.bivav.micdrop.core.ShiftState
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class ClipsTest {
    private val Bench.clips get() = controller.clips
    private val Bench.saved get() = ClipboardStore(folder).list(System.currentTimeMillis())
    private fun texts(clips: List<Clip>) = clips.map { it.text }
    private val Bench.recent get() = texts(copied.list!!.recent)
    private val Bench.favourites get() = texts(copied.list!!.favourites)
    private fun Bench.clip(text: String) = copied.list!!.clips.single { it.text == text }
    private fun Bench.turnOn() = settings { it.copy(keepsClipboard = true) }
    private fun Bench.open() {
        clips.show()
        pass(10)
    }

    /** The panel is open, with these on it, the last one first. */
    private fun Bench.openWith(vararg texts: String) {
        turnOn()
        texts.forEach { copy(it) }
        open()
    }

    private fun Bench.edit(text: String) {
        clips.edit(clip(text))
        pass(10)
    }

    // Keeping

    @Test fun `every copy is kept, exactly as it is`() = bench {
        turnOn()
        copy(" one\n")
        copy("two")
        open()
        assertEquals(listOf("two", " one\n"), recent)
    }

    @Test fun `nothing is read while it is off`() = bench {
        copy("one")
        controller.closed()
        controller.opened()
        open()
        assertEquals(0, clipboard.reads)
        assertFalse(copied.isOn)
        assertTrue(recent.isEmpty())
    }

    @Test fun `turning it on in the panel keeps what is on the clipboard now`() = bench {
        copy("one")
        open()
        clips.turnOn()
        pass(10)
        assertTrue(copied.isOn)
        assertEquals(listOf("one"), recent)
        copy("two")
        assertEquals(listOf("two", "one"), recent)
    }

    @Test fun `turning it off keeps what is there`() = bench {
        openWith("one")
        controller.closed()
        settings { it.copy(keepsClipboard = false) }
        copy("two")
        open()
        assertFalse(copied.isOn)
        assertEquals(listOf("one"), recent)
        clips.type(clip("one"))
        pass(10)
        assertEquals(Screen.KEYS, screen)
    }

    @Test fun `opening the keyboard looks once at what was copied before`() = bench {
        turnOn()
        controller.closed()
        clipboard.put("while it slept")
        controller.opened()
        pass(10)
        open()
        assertEquals(listOf("while it slept"), recent)
        clips.delete(clip("while it slept"))
        pass(10)
        val reads = clipboard.reads
        controller.closed()
        controller.opened()
        pass(10)
        assertTrue(saved.clips.isEmpty(), "it came back")
        assertEquals(reads, clipboard.reads)
    }

    @Test fun `secrets and pictures are not kept`() = bench {
        turnOn()
        copy("hunter2", secret = true)
        copy(null)
        open()
        assertTrue(recent.isEmpty())
    }

    // The panel

    @Test fun `a tap types it as it is, and the letters come back`() = bench("See ") { box ->
        openWith("  12 Example  Street\n")
        clips.type(clip("  12 Example  Street\n"))
        assertEquals(Screen.KEYS, screen)
        assertText("See   12 Example  Street\n", box)
        assertTrue(asked.isEmpty())
    }

    @Test fun `it teaches nothing, and what is typed around it is learned`() = bench { box ->
        openWith("zanzibar quokka ")
        clips.hide()
        type("hello wombat ")
        open()
        clips.type(clip("zanzibar quokka "))
        type("numbat ")
        assertText("Hello wombat zanzibar quokka numbat ", box)
        box.send()
        pass(1000)
        controller.closed()
        pass(100)
        assertEquals(3, learned.count) // hello, wombat and numbat
    }

    /** Punctuation takes the place of the space of a picked word, but this isn't typed. */
    @Test fun `it changes nothing before it`() = bench { box ->
        openWith(".")
        clips.hide()
        type("tomorr")
        pass(100)
        typing.pickSuggestion("Tomorrow")
        open()
        clips.type(clip("."))
        assertText("Tomorrow .", box)
    }

    @Test fun `the way back leads to the letters`() = bench {
        openWith("one")
        assertEquals(Screen.CLIPBOARD, screen)
        clips.hide()
        assertEquals(Screen.KEYS, screen)
        controller.showEmoji()
        clips.show()
        assertEquals(Screen.CLIPBOARD, screen)
    }

    @Test fun `a new copy shows up while it is open`() = bench {
        openWith("one")
        copy("two")
        assertEquals(listOf("two", "one"), recent)
    }

    @Test fun `favourites first, and clearing leaves them`() = bench {
        openWith("one", "two", "three")
        clips.setFavourite(clip("one"), true)
        pass(10)
        clips.setFavourite(clip("two"), true)
        assertEquals(listOf("two", "one"), favourites) // at once
        assertEquals(listOf("three"), recent)
        pass(10)
        clips.setFavourite(clip("one"), false)
        pass(10)
        assertEquals(listOf("one", "three"), recent)
        clips.clear()
        pass(10)
        assertEquals(listOf("two"), texts(copied.list!!.clips))
        assertEquals(listOf("two"), texts(saved.clips))
    }

    // The button

    @Test fun `the button hides when its room is needed`() = bench("hello there") {
        fun offered() = controller.state.offersClipboard
        assertTrue(offered())
        controller.fix()
        assertFalse(offered(), "Fixing…")
        pass(100)
        assertFalse(offered(), "Undo")
        type(" a")
        pass(100)
        assertFalse(offered(), "suggestions")
        dictate()
        assertFalse(offered(), "styles")
        controller.dictation.closeVoice()
        controller.dictation.endRestyle()
        pass(10)
        assertTrue(offered())
        controller.dictation.show("A message", 1000)
        assertFalse(offered(), "a message")
    }

    @Test fun `password boxes have none, and close it`() = bench {
        openWith("one")
        go(PretendBox(), BoxKind(isPassword = true, isPrivate = true, suggests = false, holdsWriting = false))
        assertEquals(Screen.KEYS, screen)
        assertTrue(shown.isPassword)
        assertFalse(controller.state.offersClipboard)
        clips.show()
        assertEquals(Screen.KEYS, screen)
        go(PretendBox())
        assertTrue(controller.state.offersClipboard)
    }

    // Editing

    @Test fun `the keys type into the text and nowhere else`() = bench("app ") { box ->
        openWith("Meeting at 3")
        edit("Meeting at 3")
        assertEquals(Screen.CLIPBOARD_EDIT, screen)
        assertFalse(typing.swiping.isPossible)
        typing.backspace()
        type("4 pm")
        controller.returnKey()
        type("ok")
        assertEquals("Meeting at 4 pm\nOk", draft?.text)
        assertFalse(controller.state.showsSuggestions)
        clips.save()
        pass(10)
        assertEquals(Screen.CLIPBOARD, screen)
        assertNull(draft)
        assertEquals(listOf("Meeting at 4 pm\nOk"), recent)
        assertEquals(listOf("Meeting at 4 pm\nOk"), texts(saved.recent))
        controller.closed()
        pass(1000)
        assertEquals("app ", box.text)
        assertEquals(0, box.returns)
        assertEquals(0, learned.count)
        assertTrue(asked.isEmpty())
    }

    @Test fun `return makes a line in boxes where it sends, too`() = bench(kind = BoxKind(returnActs = true, returnIsPrimary = true)) { box ->
        openWith("one")
        edit("one")
        controller.returnKey()
        assertEquals("one\n", draft?.text)
        assertEquals(0, box.returns)
    }

    @Test fun `the cursor goes where it is put, but not into a character`() = bench {
        openWith("a👍🏽b")
        edit("a👍🏽b")
        assertEquals(6, draft?.cursor)
        clips.moveCursor(3)
        assertEquals(1, draft?.cursor)
        type("x")
        assertEquals("ax👍🏽b", draft?.text)
        clips.moveCursor(6)
        typing.backspace()
        assertEquals("axb", draft?.text)
        clips.moveCursor(99)
        assertEquals(3, draft?.cursor)
        clips.moveCursor(0)
        typing.backspace()
        assertEquals("axb", draft?.text)
    }

    @Test fun `capitals, two spaces and deleting work as in an app`() = bench { box ->
        openWith("Hi")
        edit("Hi")
        assertEquals(ShiftState.OFF, controller.state.keys.value.shift)
        typing.space(); pass(200); typing.space()
        type("you there")
        assertEquals("Hi. You there", draft?.text)
        typing.deleteWord()
        assertEquals("Hi. You ", draft?.text)
        typing.startDeleting()
        pass(5000)
        assertEquals("", draft?.text)
        assertEquals(ShiftState.ONCE, controller.state.keys.value.shift)
        assertEquals("", box.text)
    }

    @Test fun `an emoji goes into the text too`() = bench { box ->
        openWith("one")
        edit("one")
        controller.showEmoji()
        controller.typeEmoji("👍")
        assertEquals("one👍", draft?.text)
        controller.hideEmoji()
        assertEquals(Screen.CLIPBOARD_EDIT, screen)
        typing.backspace()
        assertEquals("one", draft?.text)
        assertEquals("", box.text)
    }

    @Test fun `cancelling or closing the keyboard leaves it as it was`() = bench {
        openWith("one")
        edit("one")
        type("x")
        clips.stopEditing()
        assertEquals(Screen.CLIPBOARD, screen)
        assertEquals(listOf("one"), recent)
        edit("one")
        type("x")
        controller.closed()
        pass(10)
        assertNull(draft)
        assertEquals(Screen.KEYS, screen)
        assertEquals(listOf("one"), texts(saved.recent))
    }

    @Test fun `only text worth keeping can be saved`() = bench {
        openWith("a")
        edit("a")
        assertTrue(assertNotNull(draft).canBeSaved)
        typing.backspace()
        type(" ")
        assertFalse(assertNotNull(draft).canBeSaved)
        clips.save()
        assertEquals(Screen.CLIPBOARD_EDIT, screen)
    }

    @Test fun `one that was edited stays in its place`() = bench {
        openWith("one", "two", "three")
        edit("one")
        repeat(3) { typing.backspace() }
        type("1")
        clips.save()
        pass(10)
        assertEquals(listOf("three", "two", "1"), recent)
    }

    @Test fun `going to a password box ends it`() = bench {
        openWith("one")
        edit("one")
        go(PretendBox(), BoxKind(isPassword = true))
        assertNull(draft)
        assertEquals(Screen.KEYS, screen)
    }

    @Test fun `letters after editing go to the app again`() = bench { box ->
        openWith("one")
        edit("one")
        type("x")
        clips.stopEditing()
        clips.hide()
        type("hi")
        assertText("Hi", box)
    }
}
