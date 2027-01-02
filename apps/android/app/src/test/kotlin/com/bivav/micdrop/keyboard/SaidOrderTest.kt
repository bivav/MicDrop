package com.bivav.micdrop.keyboard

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
        assertText("see you there", box)
        assertEquals(setOf(Status.RAW_ONLY), kept.map { it.status }.toSet())
        assertEquals(4, kept.size) // "mic drop" alone says nothing
    }

    @Test fun `only the selected text is changed`() = bench("Hi Ram. kal milte hain, 6 baje Bye") { box ->
        box.select(8, 30)
        pass(50)
        orderGets("replace", "See you tomorrow at 6.")
        assertNull(say("Mic drop, translate this into English"))
        assertContains(sent.last(), """<text>\nkal milte hain, 6 baje\n</text>""")
        assertText("Hi Ram. See you tomorrow at 6. Bye", box)
        assertNull(say("Mic drop, undo"))
        assertText("Hi Ram. kal milte hain, 6 baje Bye", box)
        box.select(8, 30)
        pass(50)
        orderGets("clear")
        assertNull(say("Mic drop, delete that"))
        assertText("Hi Ram.  Bye", box)
    }

    /** Or the app doesn't say what is selected. */
    @Test fun `a selection that can't be read whole stays`() = bench("a".repeat(10_001)) { box ->
        box.select(0, box.text.length)
        pass(50)
        orderGets("replace", "ok")
        assertEquals(Strings.Message.orderPicked, say("Mic drop, make this formal"))
        assertEquals(listOf("transcriptions"), asked)
        assertEquals(10_001, box.text.length)
    }

    @Test fun `all of a long text is read, and it can be emptied`() {
        val text = (1..90).joinToString("\n") { "This is line number $it of a long text, which goes on." }
        bench(text) { box ->
            box.select(2500)
            pass(50)
            orderGets("clear")
            assertNull(say("Mic drop, delete everything"))
            assertContains(sent.last(), "<text>\\n" + text.replace("\n", "\\n") + "\\n</text>")
            assertText("", box)
            assertNull(say("Mic drop, undo"))
            assertText(text, box)
        }
    }

    @Test fun `of a very long text the end is changed, and a message says so`() = bench("word ".repeat(2500) + "end") { box ->
        orderGets("replace", "The end.")
        assertEquals(Strings.Message.orderPart, say("Mic drop, make it shorter"))
        assertContains(sent.last(), "<text part=")
        assertText("word ".repeat(501) + "The end.", box)
        assertEquals(listOf("The end."), kept.map { it.cleaned })
    }

    /** What was said before "mic drop" belongs to the text, at the cursor. */
    @Test fun `an order in the middle of talking`() = bench("kal milte hain, Bye") { box ->
        box.select(15)
        pass(50)
        orderGets("replace", "See you tomorrow.")
        assertNull(say("6 baje. Mic drop, translate this into English"))
        assertContains(sent.last(), """<said_before>\nHello there.\n</said_before>""")
        assertContains(sent.last(), """<text>\nkal milte hain, Hello there. Bye\n</text>""")
        assertText("See you tomorrow.", box)
        assertNull(say("Mic drop, undo"))
        assertText("kal milte hain, Bye", box)
    }

    /** They aren't lost, and written as every dictation: exactly as said when the mic was held. */
    @Test fun `what was said before an order that fails is typed`() {
        for ((place, why) in listOf("cannot" to Strings.Message.orderCannot, "no_text" to Strings.Message.nothingToChange)) bench("Hi Ram. Bye") { box ->
            box.select(7)
            pass(50)
            orderGets(place)
            assertEquals(why, say("I'll be late. Mic drop, send it"))
            assertText("Hi Ram. Hello there. Bye", box)
            assertEquals(listOf("Hello there."), kept.map { it.cleaned })
        }
        bench("Hi Ram.") { box ->
            orderGets("replace", "ok") { throw IOException("No connection") }
            assertEquals(Strings.Message.offline, say("I'll be late. Mic drop, make it polite"))
            assertText("Hi Ram. Hello there.", box)
            assertEquals(listOf(Status.RAW_ONLY), kept.map { it.status }) // History can try it again
        }
        bench("Hi Ram.") { box ->
            orderGets("cannot")
            transcript = "i'll be late. Mic drop, send it"
            dictate(raw = true)
            assertText("Hi Ram. i'll be late", box) // as Raw is written
        }
        bench("12 Lake Road", BoxKind(holdsWriting = false)) { box ->
            assertEquals(Strings.Message.orderNotHere, say("Flat 3. Mic drop, make it shorter"))
            assertText("12 Lake Road Hello there.", box)
        }
    }

    /** Redo comes first: after new words there is nothing to do again. Both are in the box then, and the words in History. */
    @Test fun `words before a redo are typed after it`() {
        for (redo in listOf("redo", "bring it again")) bench("hey can u send me the files") { box -> // known here, and said in other words
            orderGets("replace", "Could you please send me the files?")
            say("Mic drop, make this formal")
            say("Mic drop, undo")
            orderGets("redo")
            assertNull(say("See you at the station at nine. Mic drop, $redo"))
            assertText("Could you please send me the files? Hello there.", box)
            assertEquals("Hello there.", kept.single { it.raw!!.startsWith("See you") }.cleaned)
            assertEquals(Strings.Message.nothingToRedo, say("See you at the station at nine. Mic drop, $redo"))
            assertText("Could you please send me the files? Hello there. Hello there.", box)
        }
    }

    /** What they take back before it is in the box is still in History, as every dictation that was undone. */
    @Test fun `words that an order takes back stay in History`() = bench("Hi Ram.") { box ->
        orderGets("undo")
        val said = listOf("See you at nine. Mic drop, undo", "See you at nine. Mic drop, go back to how it was")
        for (words in said) {
            assertNull(say(words))
            assertText("Hi Ram.", box)
        }
        orderGets("clear")
        val last = "See you at ten. Mic drop, delete everything"
        assertNull(say(last))
        assertText("", box)
        assertEquals((said + last).toSet(), kept.map { it.raw }.toSet())
        settings { it.copy(keepsHistory = false) }
        say("See you at six. Mic drop, undo")
        assertEquals(3, kept.size)
    }

    /** The whole sentence is typed, and the next one is no order. */
    @Test fun `a sentence that ends with mic drop is typed`() {
        for (words in listOf("My friend made Mic Drop.", "He won the debate, mic drop.")) bench { box ->
            assertNull(say(words))
            assertText("Hello there.", box)
            assertNull(say("write to me when you are home"))
            assertText("Hello there. Hello there.", box)
            assertFalse(sent.any(::isOrder), words)
        }
    }

    @Test fun `a question is answered on the clipboard`() = bench("kal aayenge") { box ->
        box.select(4)
        pass(50)
        orderGets("answer", "It means that they will come.")
        assertEquals(Strings.Message.orderAnswered, say("Mic drop, what does this mean?"))
        assertEquals("It means that they will come.", clipboard.copied)
        assertText("kal aayenge", box)
        assertEquals(4, box.start)
        assertEquals(listOf("It means that they will come."), kept.map { it.cleaned })
    }

    @Test fun `something new goes below what is there`() = bench("Hi Ram, see you at 6.\n") { box ->
        orderGets("add", "Happy birthday, sis!")
        assertNull(say("Mic drop, a birthday wish for my sister"))
        assertText("Hi Ram, see you at 6.\n\nHappy birthday, sis!", box)
    }

    /** "Mic drop", a pause that ends the dictation, and then what to do. */
    @Test fun `after mic drop alone the next words are the order`() = bench("hey can u send me the files") { box ->
        orderGets("replace", "Could you please send me the files?")
        assertEquals(Strings.Message.orderEmpty, say("Mic drop."))
        controller.closed() // it may close meanwhile
        controller.opened()
        say("") // a cough
        transcript = "Make this formal"
        dictate()
        assertText("Could you please send me the files?", box)
        say("Make this formal")
        assertText("Could you please send me the files? Hello there.", box) // only once
        say("Mic drop.")
        pass(15_000)
        say("Make this formal")
        assertText("Could you please send me the files? Hello there. Hello there.", box) // too late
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

    /** Said after other words, those are typed and it isn't. */
    @Test fun `Raw that is typed as it is said ends where an order begins`() = bench("Hi.") { box ->
        settings { it.copy(typesRawLive = true) }
        orderGets("replace", "Hi, see you.")
        controller.dictation.holdMic()
        pass(1000)
        for ((piece, shown) in listOf("so " to "Hi. so", "see you. " to "Hi. so see you", "Mic " to "Hi. so see you", "drop, " to "Hi. so see you", "make " to "Hi. so see you")) {
            line.say(piece)
            pass(30)
            assertEquals(shown, box.text)
        }
        line.end = LiveLine.Heard("so see you. Mic drop, make it short", isWhole = true)
        controller.dictation.tapMic()
        assertText("Hi, see you.", box)
        assertContains(sent.last(), """<text>\nHi. so see you\n</text>""")
        assertNull(say("Mic drop, undo"))
        assertText("Hi. so see you", box)
        assertNull(say("Mic drop, undo"))
        assertText("Hi.", box)
    }
}
