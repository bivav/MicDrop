package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.SettingsStore
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.WritingStyle.BALANCED
import com.bivav.micdrop.core.WritingStyle.POLISH
import com.bivav.micdrop.core.WritingStyle.RAW
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The row after a dictation, or for typed text: ✕, Raw, Balanced and Polish. */
class StylesTest {
    private val said = "um so can you maybe send me the files from yesterday"
    private val balanced = "Can you maybe send me the files from yesterday?"
    private val polished = "Can you send me the files from yesterday?"
    private val further = "Could you send me the files from yesterday?"

    private val Bench.styles get() = controller.styles
    private val Bench.row get() = shown.row
    private fun Bench.versions(way: WritingStyle) = row?.versions?.get(way).orEmpty()

    /** Taps the mic, talks and taps ✓. What was asked for that is forgotten. */
    private fun Bench.say(style: WritingStyle) {
        settings { it.copy(style = style) }
        transcript = said
        answers(if (style == POLISH) polished else balanced)
        dictate()
        asked.clear()
    }

    private fun Bench.choose(way: WritingStyle) {
        styles.choose(way)
        pass(10)
    }

    @Test fun `the row shows how it was written`() {
        for (style in WritingStyle.entries) bench { box ->
            say(style)
            assertEquals(style, row?.way)
            assertText(mapOf(RAW to said, BALANCED to balanced, POLISH to polished).getValue(style), box)
        }
    }

    @Test fun `an option writes its first version, and Polish the next with one more tap`() = bench { box ->
        say(RAW)
        answers(polished, further)
        choose(POLISH)
        assertText(polished, box)
        assertEquals(POLISH, row?.way)
        assertEquals(listOf(polished), versions(POLISH))
        choose(POLISH)
        assertText(further, box)
        assertEquals(listOf(polished, further), versions(POLISH))
    }

    @Test fun `Polish goes on from how the dictation was written`() = bench("Hi Ram.") { box ->
        say(POLISH)
        answers("Hi Ram. $further")
        choose(POLISH)
        assertTrue("Hi Ram. $polished" in sent.last(), sent.last())
        assertText("Hi Ram. $further", box)
    }

    /** Polish may have left something out. */
    @Test fun `Balanced has everything that was said, and no next step`() {
        for (style in listOf(RAW, POLISH)) bench { box ->
            say(style)
            answers(balanced)
            choose(BALANCED)
            assertTrue(said in sent.last(), sent.last())
            assertText(balanced, box)
            asked.clear()
            choose(BALANCED)
            assertText(balanced, box)
            assertEquals(emptyList(), asked)
        }
    }

    @Test fun `coming back to an option shows its last version without asking`() = bench("Hi Ram.") { box ->
        say(POLISH)
        answers("Hi Ram. $further", "Hi Ram. $balanced")
        choose(POLISH)
        choose(BALANCED)
        assertText("Hi Ram. $balanced", box)
        asked.clear()
        for ((way, text) in listOf(POLISH to further, RAW to said, BALANCED to balanced, POLISH to further, RAW to said)) {
            choose(way)
            assertText("Hi Ram. $text", box)
            assertEquals(way, row?.way)
        }
        choose(RAW) // has no next step
        assertText("Hi Ram. $said", box)
        assertEquals(emptyList(), asked)
    }

    @Test fun `right after a dictation, going to raw and back asks nothing`() = bench("Hey.") { box ->
        say(BALANCED)
        choose(RAW)
        assertText("Hey. $said", box)
        choose(BALANCED)
        assertText("Hey. $balanced", box)
        assertEquals(emptyList(), asked)
    }

    @Test fun `a double tap goes one step`() = bench { _ ->
        say(RAW)
        answers(polished, further)
        styles.tap(POLISH)
        pass(200)
        styles.tap(POLISH)
        pass(10)
        assertEquals(1, versions(POLISH).size)
        styles.tap(RAW) // another one is not a double tap
        pass(10)
        assertEquals(RAW, row?.way)
        styles.tap(POLISH)
        pass(Design.Time.doubleTapMic + 10)
        styles.tap(POLISH)
        pass(10)
        assertEquals(2, versions(POLISH).size)
    }

    /** "10:30, no wait, 11:15": the time that was taken back can go. One that was written can't. */
    @Test fun `a time that was taken back can go`() = bench { box ->
        settings { it.copy(style = RAW) }
        transcript = "ok so the meeting is at 10:30, no wait, 11:15 on friday"
        dictate()
        answers("The meeting is at 11:15 on Friday.", "The meeting is on Friday.")
        choose(POLISH)
        assertText("The meeting is at 11:15 on Friday.", box)
        choose(POLISH)
        assertEquals(Mic.Message(Strings.Message.cannotRewrite), mic)
        assertText("The meeting is at 11:15 on Friday.", box)
        assertEquals(POLISH, row?.way)
    }

    @Test fun `the letters that were asked for stay`() = bench { box ->
        settings { it.copy(style = BALANCED) }
        transcript = "malai bholi phone gara hai in nepali"
        answers("मलाई भोलि phone गर है।", "भोलि phone गर")
        dictate()
        assertText("मलाई भोलि phone गर है।", box)
        choose(POLISH)
        assertText("भोलि phone गर", box)
        assertTrue("Devanagari" in sent.last(), sent.last())
        choose(RAW)
        assertText("malai bholi phone gara hai", box)
    }

    /** Heard in Nepali letters, English words too: Raw is spelled once, and is there at once from then on. */
    @Test fun `Raw is spelled when it was heard in other letters`() = bench("Hi. ") { box ->
        settings { it.copy(style = BALANCED) }
        transcript = "यो किबोर्ड रिडिजाइन गर्दै छु।"
        answers("Redesigning this keyboard.", "रिडिजाइन = redesign")
        dictate()
        assertText("Hi. Redesigning this keyboard.", box)
        asked.clear()
        for (way in listOf(RAW, BALANCED, RAW)) {
            choose(way)
            assertText(if (way == RAW) "Hi. yo keyboard redesign gardai chu" else "Hi. Redesigning this keyboard.", box)
        }
        assertEquals(1, asked.size)
        assertTrue("You find the English words" in sent.last(), sent.last())
    }

    /** Without the internet the rules spell it, and the next time it is asked for again. */
    @Test fun `Raw is asked for again when there was no answer`() = bench { box ->
        settings { it.copy(style = BALANCED) }
        transcript = "यो किबोर्ड रिडिजाइन गर्दै छु।"
        answers("Redesigning this keyboard.", "रिडिजाइन = redesign")
        dictate()
        offline = true
        choose(RAW)
        assertText("yo keyboard ridijaina gardai chu", box)
        choose(BALANCED)
        offline = false
        choose(RAW)
        assertText("yo keyboard redesign gardai chu", box)
    }

    /** The keyboard goes to another box, or ✕, while OpenAI spells a Raw dictation. */
    @Test fun `while Raw is spelled nothing goes into another box, or in at all after ✕`() = bench { box ->
        settings { it.copy(style = RAW) }
        transcript = "यो रिडिजाइन छ"
        answer = { controller.dictation.cancel(); "रिडिजाइन = redesign" }
        dictate()
        assertText("", box)
        assertTrue(history.all().isEmpty())
        val other = PretendBox()
        answer = { go(other); "रिडिजाइन = redesign" }
        dictate()
        assertText("", box)
        assertText("", other)
        assertEquals("yo redesign cha", history.all().single().cleaned)
    }

    /** Balanced after Raw starts from the good spelling. */
    @Test fun `what Raw was spelled as is what Balanced starts from`() = bench { box ->
        settings { it.copy(style = RAW) }
        transcript = "यो किबोर्ड रिडिजाइन गर्दै छु।"
        answers("रिडिजाइन = redesign", "Yo keyboard redesign gardai chu.")
        dictate()
        assertText("yo keyboard redesign gardai chu", box)
        choose(BALANCED)
        assertTrue("yo keyboard redesign gardai chu" in sent.last(), sent.last())
    }

    @Test fun `what is chosen is how the next dictation is written`() = bench { box ->
        say(POLISH)
        choose(RAW)
        assertEquals(RAW, shown.style)
        assertEquals(RAW, SettingsStore(folder).load().style)
        styles.close()
        typing.type(".")
        asked.clear()
        dictate()
        assertEquals(listOf("transcriptions"), asked)
        assertText("$said. $said", box)
    }

    @Test fun `the pill goes round the three, and never to raw while it listens`() = bench { _ ->
        val seen = List(4) { shown.style.also { controller.nextStyle() } }
        assertEquals(listOf(BALANCED, POLISH, RAW, BALANCED), seen)
        assertEquals(POLISH, shown.style)
        controller.dictation.tapMic()
        controller.nextStyle() // still starting
        assertEquals(POLISH, shown.style)
        pass(1000)
        controller.nextStyle()
        assertEquals(BALANCED, shown.style)
        controller.nextStyle()
        assertEquals(POLISH, shown.style)
        answers(polished)
        controller.dictation.tapMic()
        pass(10)
        assertEquals(POLISH, row?.way)
    }

    @Test fun `with Raw chosen, the mic types what was said`() = bench { box ->
        settings { it.copy(style = RAW) }
        controller.dictation.tapMic()
        pass(1000)
        assertEquals(Mic.Recording(0, isRaw = true), mic.let { (it as Mic.Recording).copy(seconds = 0) })
        controller.dictation.tapMic()
        assertText("so um hello there", box)
        assertEquals(listOf("transcriptions"), asked)
    }

    @Test fun `when there is no next step it says so, and nothing changes`() = bench { box ->
        say(POLISH)
        answers(polished)
        choose(POLISH)
        assertEquals(Mic.Message(Strings.Message.looksGood), mic)
        assertText(polished, box)
        pass(3000)
        assertEquals(Mic.Idle, mic)
        assertEquals(POLISH, row?.way)
        assertEquals(listOf(polished), versions(POLISH))
    }

    @Test fun `without a connection the text and the choice stay`() = bench { box ->
        say(BALANCED)
        offline = true
        choose(POLISH)
        assertEquals(Mic.Message(Strings.Message.offline), mic)
        assertText(balanced, box)
        assertEquals(BALANCED, row?.way)
        assertEquals(BALANCED, shown.style)
        assertFalse(row!!.isWorking)
    }

    @Test fun `the cross closes the row and leaves the text, also while something is written`() = bench { box ->
        say(BALANCED)
        styles.close()
        assertNull(row)
        assertText(balanced, box)
        say(BALANCED)
        answers(polished)
        meanwhile = { styles.close() }
        choose(POLISH)
        assertNull(row)
        assertText("$balanced $balanced", box)
    }

    @Test fun `the row goes away once the text changes`() = bench { box ->
        say(BALANCED)
        typing.type("x")
        assertNull(row)
        say(BALANCED)
        box.select(0)
        pass(50)
        assertNull(row)
    }

    @Test fun `it goes by time only while nothing was written for it`() = bench { _ ->
        say(BALANCED)
        pass(29_000)
        assertNotNull(row)
        pass(2000)
        assertNull(row)
        say(BALANCED)
        answers(polished)
        choose(POLISH)
        pass(60_000)
        assertNotNull(row)
    }

    @Test fun `text changed while it is rewritten stays as the user left it`() = bench { box ->
        say(BALANCED)
        answers(polished)
        meanwhile = { box.text = "Something else"; box.select(3) }
        choose(POLISH)
        assertText("Something else", box)
        assertNull(row)
    }

    @Test fun `never written into another box`() = bench { box ->
        say(BALANCED)
        answers(polished)
        val other = PretendBox(balanced)
        meanwhile = { go(other) }
        choose(POLISH)
        assertText(balanced, box)
        assertText(balanced, other)
    }

    @Test fun `in MicDrop's own boxes`() = bench { box ->
        box.tellsAtOnce = true
        say(BALANCED)
        choose(RAW) // before the keyboard compares its copy with the app
        assertEquals(said, box.text)
        repeat(3) { typing.backspace() }
        assertText(said.dropLast(3), box)
    }

    @Test fun `dictated words are learned once settled`() = bench { _ ->
        answers("Timi kasto chau")
        dictate()
        pass(31_000)
        assertEquals(3, learned.count)
    }

    @Test fun `what follows the dictation is part of the message`() = bench("Hi Ram, . See you.") { box ->
        box.select(8)
        pass(50)
        say(RAW)
        assertText("Hi Ram, $said. See you.", box)
        answers("Hi Ram, please send me yesterday's files. See you.")
        choose(POLISH)
        assertTrue("Hi Ram, $said. See you." in sent.last(), sent.last())
        assertText("Hi Ram, please send me yesterday's files. See you.", box)
        choose(RAW)
        assertText("Hi Ram, $said. See you.", box)
    }

    // Typed by hand

    @Test fun `the star opens the row and changes nothing`() = bench { box ->
        type("can you send me the files from yesterday?")
        val typed = box.text
        controller.openStyles()
        assertNotNull(row)
        assertNull(row?.way)
        assertText(typed, box)
        assertEquals(emptyList(), asked)
        pass(60_000)
        assertNotNull(row)
        styles.close()
        assertNull(row)
        assertEquals(BALANCED, shown.style)
    }

    @Test fun `typed text is polished step by step, and Raw brings it back`() = bench { box ->
        type("can you send me the files from yesterday?")
        val typed = box.text
        controller.openStyles()
        pass(600)
        val twice = "Please send me the files from yesterday."
        answers(further, twice, typed)
        choose(POLISH)
        assertText(further, box)
        assertEquals(POLISH, shown.style)
        choose(POLISH)
        assertText(twice, box)
        choose(BALANCED)
        assertTrue(typed in sent.last(), "Balanced starts from what was typed: ${sent.last()}")
        assertText(typed, box)
        assertEquals(Mic.Message(Strings.Message.looksGood), mic)
        assertEquals(BALANCED, row?.way)
        pass(3000)
        asked.clear()
        choose(POLISH)
        assertText(twice, box)
        choose(RAW)
        assertText(typed, box)
        assertEquals(emptyList(), asked)
        assertEquals(typed, typing.run.text) // it is still what the user typed, and is learned
    }

    @Test fun `the star's own double tap chooses nothing`() = bench { _ ->
        type("hello there")
        controller.openStyles()
        pass(200)
        styles.tap(POLISH)
        pass(10)
        assertNull(row?.way)
        assertEquals(emptyList(), asked)
        pass(500)
        answers("Hello there!")
        styles.tap(POLISH)
        pass(10)
        assertEquals(POLISH, row?.way)
    }

    @Test fun `no row for nothing, for selected text or in a password box`() = bench { _ ->
        controller.openStyles()
        assertNull(row)
        val some = PretendBox("hello there")
        go(some)
        some.select(0, 5)
        pass(50)
        controller.openStyles()
        styles.choose(POLISH)
        assertEquals(Mic.Message(Strings.Message.deselectFirst), mic)
        assertEquals(emptyList(), asked)
        go(PretendBox("hunter"), BoxKind(holdsWriting = false, suggests = false, isPassword = true, isPrivate = true))
        controller.openStyles()
        assertNull(row)
    }

    @Test fun `sending the message closes the row`() = bench { box ->
        type("hello there")
        controller.openStyles()
        box.send()
        pass(50)
        assertNull(row)
    }

    @Test fun `closing the keyboard closes the row, and stops what is written`() = bench { box ->
        type("hello there")
        controller.openStyles()
        answers("Hello there!")
        meanwhile = { controller.closed() }
        choose(POLISH)
        assertNull(row)
        assertText("Hello there", box)
    }
}
