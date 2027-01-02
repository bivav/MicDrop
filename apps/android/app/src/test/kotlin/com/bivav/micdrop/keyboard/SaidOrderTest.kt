package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.ClipList
import com.bivav.micdrop.core.ClipboardStore
import com.bivav.micdrop.core.DictationRecord.Status
import com.bivav.micdrop.core.LiveLine
import com.bivav.micdrop.core.WritingLanguage
import com.bivav.micdrop.core.generated.Strings
import java.io.IOException
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** "Mic drop, …" from the mic to the text in the box. What counts as an order: `shared/examples/orders.json`. What OpenAI is asked: `OrderRequestTest`. */
class SaidOrderTest {
    /** What the strip says at the end, if anything. */
    private fun Bench.say(words: String): String? {
        pass(5000) // the message before is gone
        asked.clear()
        transcript = words
        dictate()
        return (mic as? Mic.Message)?.text.also { if (it == null) assertEquals(Mic.Idle, mic, words) }
    }

    /** OpenAI's answer to an order, as it is inside its reply. [during]: while it is working on it. */
    private fun Bench.orderGets(place: String, text: String = "", during: () -> Unit = {}) {
        answer = { sent ->
            if (!isOrder(sent)) "Hello there." else {
                during()
                """{\"place\":\"$place\",\"text\":\"$text\"}"""
            }
        }
    }

    private fun isOrder(sent: String) = "You carry out one spoken order" in sent
    private val Bench.kept get() = history.all()

    @Test fun `it translates what is written, wherever the cursor is`() = bench("kal milte hain, 6 baje") { box ->
        box.select(10)
        pass(50)
        orderGets("replace", "See you tomorrow at 6.")
        assertNull(say("Mic drop, translate what's written here into English"))
        assertText("See you tomorrow at 6.", box)
        assertContains(sent.last(), """<text>\nkal milte hain, 6 baje\n</text>""")
        assertNull(shown.row) // there is no dictation it could be for
        assertEquals(listOf<Any?>(Status.DONE, "Mic drop, translate what's written here into English", "See you tomorrow at 6."),
            kept.single().run { listOf(status, raw, cleaned) })
    }

    @Test fun `undo and redo are done without asking anybody`() = bench("hey can u send me the files") { box ->
        orderGets("replace", "Could you please send me the files?")
        assertNull(say("Mic drop, make this formal"))
        assertText("Could you please send me the files?", box)
        assertNull(say("Mic drop, undo"))
        assertEquals(listOf("transcriptions"), asked) // only what was said, not what to do about it
        assertText("hey can u send me the files", box)
        assertNull(say("Mic drop, redo that"))
        assertText("Could you please send me the files?", box)
        orderGets("undo")
        assertNull(say("Mic drop, go back to how it was")) // said in other words
        assertText("hey can u send me the files", box)
        assertEquals(Strings.Message.nothingToUndo, say("Mic drop, undo"))
        assertText("hey can u send me the files", box)
        orderGets("redo")
        assertNull(say("Mic drop, bring it again"))
        assertEquals(Strings.Message.nothingToRedo, say("Mic drop, redo"))
        assertEquals(listOf("Could you please send me the files?"), kept.mapNotNull { it.cleaned })
        // An undo that worked isn't kept
        assertEquals(setOf("Mic drop, undo", "Mic drop, redo"), kept.filter { it.cleaned == null }.map { it.raw }.toSet())
    }

    @Test fun `undo takes back a dictation in the middle of a text, and what was typed`() = bench("Hi Ram. See you soon.") { box ->
        box.select(8)
        pass(50)
        assertNull(say("um hello there"))
        assertText("Hi Ram. Hello there.See you soon.", box)
        assertNull(say("Mic drop, undo"))
        assertText("Hi Ram. See you soon.", box)
        assertNull(shown.row)
        type("ok")
        say("Mic drop, undo")
        assertText("Hi Ram. See you soon.", box)
    }

    @Test fun `it writes in an empty box`() = bench { box ->
        orderGets("replace", "Sorry, I'm busy today.")
        assertNull(say("Mic drop, write that I'm busy today"))
        assertContains(sent.last(), "<no_text>")
        assertText("Sorry, I'm busy today.", box)
        assertNull(say("Mic drop, undo"))
        assertText("", box)
        orderGets("no_text")
        assertEquals(Strings.Message.nothingToChange, say("Mic drop, translate this to English"))
    }

    @Test fun `what it can't do changes nothing, and its words are kept`() = bench("see you there") { box ->
        orderGets("cannot")
        assertEquals(Strings.Message.orderCannot, say("Mic drop, send it to Ram"))
        assertEquals(Strings.Message.orderEmpty, say("Mic drop."))
        orderGets("replace", "see you there")
        assertEquals(Strings.Message.looksGood, say("Mic drop, fix it"))
        orderGets("replace", " ")
        assertNotNull(say("Mic drop, say something odd")) // the answer was none
        orderGets("replace", "ok") { throw IOException("No connection") }
        assertEquals(Strings.Message.offline, say("Mic drop, make it longer"))
        box.select(8, 13)
        pass(50)
        assertEquals(Strings.Message.deselectFirst, say("Mic drop, make this formal"))
        assertEquals(listOf("transcriptions"), asked)
        assertText("see you there", box)
        assertEquals(setOf(Status.RAW_ONLY), kept.map { it.status }.toSet())
        assertEquals(6, kept.size)
    }

    /** Mike is somebody they know. That is typed, and never asked about as an order. */
    @Test fun `a sentence to Mike is typed`() {
        for (words in listOf("Hey Mike, drop that please", "Mike, drop the kids at school at 8", "My drop-off is at 5")) bench { box ->
            assertNull(say(words))
            assertText("Hello there.", box)
            assertFalse(sent.any(::isOrder), words)
            assertEquals(Status.DONE, kept.single().status)
        }
    }

    @Test fun `a sentence that only begins so is typed at the cursor`() = bench("Hi Ram. See you soon.") { box ->
        box.select(8)
        pass(50)
        orderGets("dictation")
        assertNull(say("Mic drop is a nice keyboard"))
        assertText("Hi Ram. Hello there.See you soon.", box)
        assertEquals(listOf("transcriptions", "completions", "completions"), asked)
        assertEquals("Mic drop is a nice keyboard", shown.row?.raw)
        assertEquals(Status.DONE, kept.single().status)
    }

    /** That of an address or a code is never read. */
    @Test fun `a box that holds no writing is not sent`() = bench("12 Lake Road", BoxKind(holdsWriting = false)) { box ->
        assertEquals(Strings.Message.orderNotHere, say("Mic drop, translate this to English"))
        assertEquals(listOf("transcriptions"), asked)
        assertText("12 Lake Road", box)
    }

    // Saved texts

    private val address = "12 Example Street\nKathmandu"
    private val odd = "Where the old mill was, third door"
    private val Bench.clips get() = ClipboardStore(folder).list(System.currentTimeMillis()).clips

    /** Favourites: a text, and its name if it has one. */
    private fun Bench.save(vararg saved: Pair<String, String>) = change { list ->
        saved.foldIndexed(list) { i, all, (text, name) -> all.saving(text, name, System.currentTimeMillis() + i) }
    }

    private fun Bench.change(change: (ClipList) -> ClipList) {
        ClipboardStore(folder).change(System.currentTimeMillis(), change)
    }

    private fun Bench.tap(text: String) {
        controller.clips.type(copied.list!!.clips.single { it.text == text })
        pass(10)
    }

    @Test fun `it types a saved text`() = bench("I live at") { box ->
        save(address to "Home address")
        assertNull(say("Mic drop, enter my home address"))
        assertText("I live at $address", box)
        assertEquals(listOf("transcriptions"), asked) // only what was said
        assertTrue(kept.isEmpty()) // the address isn't kept a second time
        assertNull(say("Mic drop, undo"))
        assertText("I live at", box)
        assertNull(say("Mic drop, redo"))
        assertText("I live at $address", box)
    }

    /** What it is for, more than any other. The text of the box is still not sent, nor is what was saved. */
    @Test fun `it types it in a box for an address`() = bench("Floor 2,", BoxKind(holdsWriting = false)) { box ->
        save(address to "Home address")
        orderGets("saved: Home address")
        assertNull(say("Mic drop, put in the place where I live"))
        assertText("Floor 2, $address", box)
        assertFalse("Floor 2" in sent.last() || "Example Street" in sent.last())
        assertContains(sent.last(), "Home address")
        orderGets("replace", "ok")
        assertEquals(Strings.Message.orderNotHere, say("Mic drop, translate this to English"))
        assertText("Floor 2, $address", box)
    }

    /** A star is enough: what it is, the phone finds out. */
    @Test fun `a favourite needs no name`() = bench { box ->
        save("+977 1 555 0142" to "", address to "")
        change { it.adding("7 Garden Lane, Lalitpur 44700", System.currentTimeMillis()) } // one that was only copied doesn't count
        assertNull(say("Mic drop, enter my home address"))
        assertText(address, box)
        assertEquals(listOf("transcriptions"), asked)
        orderGets("saved: Address")
        assertNull(say("Mic drop, put in the place where I live"))
        assertText("$address $address", box)
        assertContains(sent.last(), """\nAddress\nPhone number"}""")
        assertFalse("Garden Lane" in sent.last())
    }

    @Test fun `the user picks when it is not clear`() = bench("I live at") { box ->
        save(address to "", "7 Garden Lane, Lalitpur 44700" to "")
        assertEquals(Strings.Message.whichOne, say("Mic drop, enter my address"))
        assertEquals(Screen.CLIPBOARD, screen)
        assertText("I live at", box)
        assertTrue(kept.isEmpty())
        tap(address)
        assertEquals(Screen.KEYS, screen)
        assertText("I live at $address", box)
        // From then on a tap types only the text again.
        controller.clips.show()
        pass(10)
        tap(address)
        assertText("I live at $address$address", box)
    }

    /** Mum's number isn't "my phone number", and the address of the office isn't "my address". Hers keeps its name. */
    @Test fun `somebody else's is not typed`() = bench { box ->
        val number = "+977 1 555 0142"
        val office = "Office: $address"
        save(number to "Mum", office to "")
        for ((order, text) in listOf("type my phone number" to number, "type my address" to office)) {
            box.send()
            assertEquals(Strings.Message.whichOne, say("Mic drop, $order"))
            assertText("", box)
            assertEquals(Screen.CLIPBOARD, screen)
            tap(text)
            assertText(text, box)
        }
        assertEquals("Mum", clips.single { it.text == number }.name)
        box.send()
        assertNull(say("Mic drop, type Mum"))
        assertText(number, box)
    }

    /** OpenAI is only told "Phone number", and may take that for Dad's. */
    @Test fun `theirs is not typed for somebody else's`() = bench { box ->
        save("+977 1 555 0142" to "")
        orderGets("saved: Phone number")
        assertEquals(Strings.Message.whichOne, say("Mic drop, put in Dad's number"))
        assertText("", box)
        assertEquals(Screen.CLIPBOARD, screen)
    }

    /** It is a favourite, and nobody could know what it is: it is never said that there is none. One tap, and the next time it is known. */
    @Test fun `one that is not recognised is asked for once`() = bench { box ->
        save("Thanks!" to "", odd to "")
        change { it.adding("Order 48213", System.currentTimeMillis()) }
        assertEquals(Strings.Message.whichOne, say("Mic drop, add my home address"))
        tap(odd)
        assertText(odd, box)
        assertEquals("Home address", clips.single { it.text == odd }.name)
        for (order in listOf("Mic drop, add my home address", "Mic drop, enter my address")) {
            box.send()
            assertNull(say(order))
            assertText(odd, box)
        }
        // OpenAI found none either.
        box.send()
        orderGets("not_saved")
        assertEquals(Strings.Message.whichOne, say("Mic drop, type my passport number"))
        tap("Order 48213")
        assertNull(clips.single { it.text == "Order 48213" }.name) // one that was only copied stays so
    }

    @Test fun `one that is not saved is said so`() = bench { box ->
        orderGets("not_saved")
        assertEquals(Strings.Message.notSaved, say("Mic drop, type my passport number"))
        assertText("", box)
        assertEquals(listOf(Status.RAW_ONLY), kept.map { it.status })
        save(address to "")
        orderGets("saved: Passport")
        assertEquals(Strings.Message.notSaved, say("Mic drop, type my passport number"))
        assertText("", box)
    }

    /** It was asked about the box the order was said in. */
    @Test fun `the question goes with its box`() {
        val other = PretendBox()
        for (leave in listOf<Bench.() -> Unit>({ go(other) }, { restart(other) }, { controller.closed(); controller.opened() })) bench {
            save(odd to "")
            say("Mic drop, add my home address")
            assertEquals(Screen.CLIPBOARD, screen)
            leave()
            assertEquals(Screen.KEYS, screen)
            controller.clips.show()
            pass(10)
            tap(odd)
            assertNull(clips.single().name) // only typed, as by every tap
        }
    }

    /** Never in the wrong place, and nothing that is selected goes for it. */
    @Test fun `a saved text goes only where it was asked for`() {
        val other = PretendBox("other")
        val cases = listOf<Pair<Bench.(PretendBox) -> Unit, String>>(
            Pair({ _ -> go(other) }, Strings.Message.savedToHistory),
            Pair({ box -> controller.cursorMoved(9, 0, 1).also { box.select(0, 1) } }, Strings.Message.deselectFirst),
        )
        for ((meanwhile, message) in cases) bench("I live at") { box ->
            save(address to "")
            orderGets("saved: Address") { meanwhile(box) }
            assertEquals(message, say("Mic drop, put in the place where I live"))
            assertText("I live at", box)
            assertEquals("other", other.text)
            assertEquals(listOf(Status.RAW_ONLY), kept.map { it.status })
        }
    }

    /** What was typed by hand before it is. */
    @Test fun `a saved text teaches the learned words nothing`() = bench { box ->
        save("Quixnard Street 12, Zanzibar" to "Home address")
        type("zorblat meeting ")
        assertNull(say("Mic drop, enter my home address"))
        assertText("Zorblat meeting Quixnard Street 12, Zanzibar", box)
        controller.closed()
        pass(10)
        assertEquals(2, learned.count)
    }

    @Test fun `text that changed meanwhile is left alone`() = bench("kal milte hain") { box ->
        orderGets("replace", "See you tomorrow.") { typing.type("!") }
        assertEquals(Strings.Message.changedCannotReplace, say("Mic drop, translate this into English"))
        assertText("kal milte hain!", box)
        assertEquals(Status.RAW_ONLY, kept.single().status)
    }

    @Test fun `the cross stops it`() = bench("kal milte hain") { box ->
        orderGets("replace", "See you tomorrow.") { controller.dictation.cancel() }
        assertNull(say("Mic drop, translate this into English"))
        assertText("kal milte hain", box)
        assertTrue(kept.isEmpty())
    }

    /** Never in the wrong place. */
    @Test fun `another box, or a closed keyboard, is left alone`() {
        val other = PretendBox("other")
        for (leave in listOf<Bench.() -> Unit>({ go(other) }, { controller.closed() })) bench("kal milte hain") { box ->
            orderGets("replace", "See you tomorrow.") { leave() }
            say("Mic drop, translate this into English")
            assertText("kal milte hain", box)
            assertEquals("other", other.text)
            assertEquals(listOf<Any?>(Status.RAW_ONLY, "Mic drop, translate this into English"), kept.single().run { listOf(status, raw) })
            controller.opened()
            pass(10)
            assertEquals(Mic.Message(Strings.Message.savedToHistory), mic)
        }
    }

    @Test fun `new text is in the language that is always written in`() = bench { _ ->
        settings { it.copy(writesIn = WritingLanguage.KANNADA, names = listOf("Lumbini")) }
        orderGets("replace", "ok")
        say("Mic drop, write that I'm late")
        assertContains(sent.last(), "always write in Kannada")
        assertContains(sent.last(), ": Lumbini.")
    }

    /** With History off, nothing of what worked stays. */
    @Test fun `with History off only what failed is kept`() = bench("see you") { _ ->
        settings { it.copy(keepsHistory = false) }
        orderGets("replace", "See you soon.")
        assertNull(say("Mic drop, make it longer"))
        assertTrue(kept.isEmpty())
        orderGets("cannot")
        say("Mic drop, send it")
        assertEquals(listOf("Mic drop, send it"), kept.map { it.raw })
    }

    /** The new text teaches the learned words nothing. What was typed by hand before it is learned. */
    @Test fun `only what was typed by hand is learned`() = bench { box ->
        type("zorblat meeting ")
        orderGets("replace", "Quixnard meeting.")
        say("Mic drop, make it formal")
        assertText("Quixnard meeting. ", box) // the space after it stays
        controller.closed()
        pass(10)
        assertEquals(2, learned.count) // zorblat and meeting, not Quixnard
    }

    @Test fun `a delete key that is held stops first`() = bench("one two three") { box ->
        meanwhile = typing::startDeleting // while what was said is written down
        orderGets("replace", "1 2 3")
        assertNull(say("Mic drop, write numbers"))
        pass(3000)
        assertText("1 2 3", box)
    }

    @Test fun `Raw that is typed as it is said types nothing of an order`() = bench("call me tmrw") { box ->
        settings { it.copy(typesRawLive = true) }
        orderGets("replace", "Could you call me tomorrow?")
        controller.dictation.holdMic()
        pass(1000)
        for (piece in listOf("Mic ", "drop, ", "make ", "this ", "formal")) {
            line.say(piece)
            pass(30)
            assertEquals("call me tmrw", box.text)
        }
        line.end = LiveLine.Heard("Mic drop, make this formal", isWhole = true)
        controller.dictation.tapMic()
        assertText("Could you call me tomorrow?", box)
        assertEquals(listOf("completions"), asked)
    }
}
