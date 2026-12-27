package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.WritingStyle.BALANCED
import com.bivav.micdrop.core.WritingStyle.POLISH
import com.bivav.micdrop.core.WritingStyle.RAW
import com.bivav.micdrop.core.generated.Strings
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The three dots: Fix, Clipboard, Undo and Redo. What is one step is in shared/examples/typing.json. */
class UndoTest {
    private val password = BoxKind(holdsWriting = false, suggests = false, isPassword = true, isPrivate = true, capitalizes = false)

    private fun Bench.menu(): Menu {
        controller.openMenu()
        return assertNotNull(shown.menu)
    }

    private fun Bench.assertUndone(expected: String, box: PretendBox) {
        controller.undo()
        assertText(expected, box)
    }

    private fun Bench.assertRedone(expected: String, box: PretendBox) {
        controller.redo()
        assertText(expected, box)
    }

    @Test fun `typed words go and come back`() = bench { box ->
        type("see you there")
        assertEquals(Menu(canUndo = true, canRedo = false), menu())
        assertUndone("See you ", box)
        assertEquals(Menu(canUndo = true, canRedo = true), shown.menu)
        assertUndone("See ", box)
        assertRedone("See you ", box)
        assertNotNull(shown.menu) // it stays for the next tap
        type("all")
        assertNull(shown.menu)
        assertFalse(menu().canRedo)
        assertText("See you all", box)
    }

    @Test fun `quick taps are all done`() = bench { box ->
        type("one two three four")
        repeat(3) { controller.undo() }
        assertText("One ", box)
        repeat(3) { controller.redo() }
        assertText("One two three four", box)
    }

    @Test fun `deleted words come back`() = bench { box ->
        type("see you")
        repeat(3) { typing.deleteWord() }
        assertEquals("", box.text)
        assertUndone("See you", box)
    }

    @Test fun `what was typed or deleted over a selection comes back`() = bench("I saw them") { box ->
        for (change in listOf({ typing.type("t") }, { typing.backspace() })) {
            box.select(6, 10)
            pass(50)
            change()
            pass(50)
            assertEquals("I saw ", box.text.take(6))
            assertUndone("I saw them", box)
        }
    }

    @Test fun `a picked word is one step with what was typed of it`() = bench("I ") { box ->
        type("tomorr")
        typing.pickSuggestion("tomorrow")
        assertText("I tomorrow ", box)
        assertUndone("I ", box)
        assertRedone("I tomorrow ", box)
    }

    @Test fun `a dictation is one step, and takes the row along`() = bench("Hi.") { box ->
        dictate()
        assertNotNull(shown.row)
        controller.dictation.closeVoice()
        assertUndone("Hi.", box)
        assertNull(shown.row)
        assertRedone("Hi. Hello there.", box)
    }

    @Test fun `a copied text is one step`() = bench { box ->
        type("see ")
        typing.paste("a copied text")
        assertUndone("See ", box)
        assertRedone("See a copied text", box)
        assertEquals("", typing.run.text) // nobody typed it, so it isn't learned
        type(" ok")
        controller.undo()
        controller.redo()
        assertEquals(" ok", typing.run.text)
    }

    @Test fun `fix is one step`() = bench("helo ther my freind ok") { box ->
        box.select(10)
        pass(50)
        answers("Hello there my friend ok")
        controller.fix()
        pass(10)
        assertText("Hello there my friend ok", box)
        assertUndone("helo ther my freind ok", box)
        assertRedone("Hello there my friend ok", box)
    }

    /** Its number and what is chosen fit the text again. */
    @Test fun `undo takes the row along`() = bench { box ->
        type("can you send me the files?")
        val typed = box.text
        controller.openStyles()
        answers("Could you send me the files?", "Please send me the files.")
        repeat(2) {
            controller.styles.choose(POLISH)
            pass(10)
        }
        assertEquals(2, shown.row?.versions?.get(POLISH)?.size)
        assertUndone("Could you send me the files?", box)
        assertEquals(POLISH, shown.row?.way)
        assertEquals(1, shown.row?.versions?.get(POLISH)?.size)
        assertUndone(typed, box)
        assertNotNull(shown.row)
        assertNull(shown.row?.way)
        controller.redo()
        assertRedone("Please send me the files.", box)
        assertEquals(2, shown.row?.versions?.get(POLISH)?.size)
        controller.styles.choose(RAW)
        assertText(typed, box)
        assertUndone("Please send me the files.", box)
        assertEquals(POLISH, shown.row?.way)
        assertEquals(POLISH, shown.style)
    }

    @Test fun `undoing words from before the row closes it`() = bench { box ->
        type("hello there")
        controller.openStyles()
        assertUndone("Hello ", box)
        assertNull(shown.row)
    }

    @Test fun `nothing is left of a sent message`() = bench(kind = BoxKind(returnActs = true)) { box ->
        type("hello")
        controller.returnKey()
        box.send()
        pass(400)
        assertEquals(Menu(canUndo = false, canRedo = false), menu())
        controller.redo()
        assertText("", box)
    }

    @Test fun `other text is never touched`() = bench { box ->
        type("see you")
        box.text = "something else"
        box.select(14)
        pass(50)
        assertFalse(menu().canUndo)
        assertUndone("something else", box)
        val other = PretendBox("see you")
        go(other)
        assertUndone("see you", other)
    }

    @Test fun `nothing is kept from a password or a closed keyboard`() = bench { box ->
        type("see you")
        controller.closed()
        controller.opened()
        assertFalse(menu().canUndo)
        val secret = PretendBox()
        go(secret, password)
        assertNull(shown.menu)
        type("hunter")
        controller.openMenu()
        assertNull(shown.menu)
        controller.undo()
        assertText("hunter", secret)
        assertEquals(0, secret.reads)
        go(box)
        assertFalse(menu().canUndo)
    }

    @Test fun `a box that says nothing has nothing to undo`() = bench { _ ->
        val box = PretendBox("text").apply { isSilent = true }
        go(box)
        type("ab")
        typing.backspace()
        assertFalse(menu().canUndo)
        controller.undo()
        assertText("textA", box)
    }

    // The dots

    @Test fun `they stay while suggestions or the row are there`() = bench("hello there") {
        fun offered() = controller.state.offersMenu
        assertTrue(offered())
        type(" a")
        pass(100)
        assertTrue(controller.state.showsSuggestions)
        assertTrue(offered())
        controller.dictation.tapMic()
        assertFalse(offered(), "starting")
        pass(1000)
        assertFalse(offered(), "listening")
        controller.dictation.tapMic()
        pass(10)
        controller.dictation.closeVoice()
        assertNotNull(shown.row)
        assertTrue(offered())
        controller.dictation.show("A message", 1000)
        assertFalse(offered(), "a message")
        pass(1000)
        controller.clips.show()
        assertFalse(offered(), "the clipboard")
    }

    @Test fun `undo works before the mic is set up`() = bench { box ->
        key = null
        controller.opened()
        assertFalse(controller.state.offersMenu) // what is missing needs the room
        type("see you")
        assertTrue(controller.state.offersMenu)
        assertUndone("See ", box)
    }

    @Test fun `Fix is dimmed for nothing and while the row is open`() = bench { box ->
        assertFalse(shown.canFix)
        type("helo ther")
        menu()
        assertTrue(shown.canFix)
        controller.openStyles()
        assertNull(shown.menu)
        assertFalse(shown.canFix)
        controller.fix()
        pass(10)
        assertEquals(emptyList(), asked)
        controller.styles.close()
        answers("Hello there")
        menu()
        controller.fix()
        assertNull(shown.menu)
        assertTrue(shown.isFixing)
        pass(10)
        assertText("Hello there", box)
        assertNull(shown.row)
        assertEquals(BALANCED, shown.style)
    }

    @Test fun `while it fixes, nothing else writes`() = bench("helo") { box ->
        answers("Hello")
        controller.fix()
        controller.fix()
        controller.openStyles()
        assertNull(shown.row)
        controller.openMenu()
        assertNull(shown.menu)
        controller.undo()
        pass(10)
        assertText("Hello", box)
        assertEquals(1, asked.size)
        assertFalse(shown.isFixing)
    }

    @Test fun `the clipboard opens from the menu, and a dictation closes it`() = bench {
        menu()
        controller.clips.show()
        assertNull(shown.menu)
        assertEquals(Screen.CLIPBOARD, screen)
        controller.clips.hide()
        menu()
        controller.dictation.tapMic()
        assertNull(shown.menu)
    }

    @Test fun `its message has the strip, so the menu closes`() = bench("helo ther") { box ->
        box.select(0, 4)
        pass(50)
        menu()
        controller.fix()
        assertNull(shown.menu)
        assertEquals(Mic.Message(Strings.Message.deselectFirst), mic)
    }
}
