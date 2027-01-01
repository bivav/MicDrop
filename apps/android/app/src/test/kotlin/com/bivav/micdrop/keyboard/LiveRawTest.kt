package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.LiveLine
import com.bivav.micdrop.core.WritingStyle
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** Raw is typed while it is said, with a line that says what the test wants. The line itself: `LiveLineTest`. */
class LiveRawTest {
    private fun live(text: String = "", test: Bench.(PretendBox) -> Unit) = bench(text) { box ->
        settings { it.copy(typesRawLive = true) }
        test(box)
    }

    private fun Bench.listen(raw: Boolean = true) {
        if (raw) controller.dictation.holdMic() else controller.dictation.tapMic()
        pass(1000)
    }

    /** What is in the box after each piece. */
    private fun Bench.say(box: PretendBox, vararg pieces: String) = pieces.map {
        line.say(it)
        pass(30)
        box.text
    }

    private fun Bench.finish(end: String, isWhole: Boolean = true) {
        line.end = LiveLine.Heard(end, isWhole)
        controller.dictation.tapMic()
        pass(500)
    }

    @Test fun `words go in while they are said`() = live("Hi Ram.") { box ->
        listen()
        // "Um" could still be the start of "um, mic drop"
        assertEquals(listOf("Hi Ram.", "Hi Ram. um so", "Hi Ram. um so let's"), say(box, "um ", "so ", "let's"))
        finish("um so let's")
        assertEquals("Hi Ram. um so let's", box.text)
        assertEquals(emptyList(), asked) // the recording isn't sent as well
        assertEquals("um so let's", history.all().single().cleaned)
        assertEquals(WritingStyle.RAW, assertNotNull(shown.row).way)
        assertTrue(line.sounds > 0)
    }

    @Test fun `no line is opened unless it is turned on and Raw`() {
        bench { box ->
            dictate(raw = true)
            assertEquals(0, line.opened)
            assertText("so um hello there", box)
            assertFalse(recorder.wasLive)
        }
        live { box ->
            dictate()
            assertEquals(0, line.opened)
            assertText("Hello there.", box)
        }
    }

    /** In English letters, like everything that is typed. How a word is written is only clear when all of it was said. */
    @Test fun `Hindi and Nepali go in in English letters, word by word`() {
        live { box ->
            listen()
            assertEquals(listOf("", "kal", "kal meet", "kal meeting", "kal meeting hai"), say(box, "क", "ल ", "meet", "ing है", " ना"))
        }
        live { box ->
            listen()
            say(box, "मलाई ", "भोलि ", "phone ", "गर ", "है ")
            assertEquals("malai bholi phone gara hai", box.text)
        }
    }

    /** Which of the two it is can become clear later: no word comes twice, and the end puts the first ones right. */
    @Test fun `the end puts the first words right in Nepali`() = live { box ->
        listen()
        assertEquals("aaj ghar jaan man chaina", say(box, "आज ", "घर ", "जान ", "मन ", "छैन ").last())
        finish("आज घर जान मन छैन।")
        assertText("aaja ghar jana man chaina", box)
    }

    @Test fun `the final words take the place of the first ones`() = live("Hi Ram.") { box ->
        listen()
        say(box, "um ", "so ", "let's ", "meet ")
        finish("Um, so let's meet on Tuesday, no, Wednesday at six")
        assertText("Hi Ram. Um so let's meet on Tuesday no Wednesday at six", box)
        controller.undo() // all of it is one step
        assertText("Hi Ram.", box)
    }

    @Test fun `the recording replaces the words of a broken line`() = live("Hi Ram.") { box ->
        transcript = "um so let's meet"
        listen()
        say(box, "um ", "sew")
        finish("um sew", isWhole = false)
        assertEquals(listOf("transcriptions"), asked)
        assertText("Hi Ram. um so let's meet", box)
    }

    /** A full stop waits until more is said: it is a gap then, or nothing at the end of a short message. */
    @Test fun `a gap goes in with the words after it`() = live { box ->
        listen()
        assertEquals(listOf("Huncha", "Huncha.. Bholi", "Huncha.. Bholi kura garamla"), say(box, "Huncha.", " Bholi", " kura garamla."))
        finish("Huncha. Bholi kura garamla.")
        assertText("Huncha.. Bholi kura garamla..", box)
    }

    /** What could still become "mic drop" waits, and nothing of it is lost. */
    @Test fun `a sentence to Mike comes a little later`() = live { box ->
        listen()
        assertEquals(listOf("", "", "", "Mike drop the"), say(box, "Mike", ", ", "drop", " the "))
        finish("Mike, drop the kids at school")
        assertText("Mike drop the kids at school", box)
        assertEquals(emptyList(), asked)
    }

    /** All of it was said before it was clear. */
    @Test fun `a word that waited to the end is typed`() = live { box ->
        listen()
        assertEquals(listOf(""), say(box, "Make"))
        finish("Make")
        assertText("Make", box)
    }

    @Test fun `never into another box, nor over what is selected`() = live { box ->
        listen()
        say(box, "Well ")
        box.select(0, 4)
        pass(50)
        say(box, "so ")
        assertEquals("Well", box.text)
        box.select(4)
        pass(50)
        assertEquals("Well so let's", say(box, "let's ").last())
        val other = PretendBox()
        go(other)
        say(other, "meet ")
        assertEquals("", other.text)
        finish("Well so let's meet")
        assertText("", other)
        assertEquals("Well so let's meet", history.all().single().cleaned)
    }

    @Test fun `what was typed between is left alone`() = live { box ->
        listen()
        say(box, "um ", "so ")
        box.insert("x")
        pass(50)
        finish("um so let's meet")
        assertText("um sox", box)
        assertEquals("um so let's meet", history.all().single().cleaned)
    }

    @Test fun `cancelling takes back what was typed`() = live("Hi Ram.") { box ->
        listen()
        say(box, "um ", "so ")
        controller.dictation.cancel()
        assertText("Hi Ram.", box)
        assertTrue(line.closed > 0)
        line.say("late ")
        assertText("Hi Ram.", box)
        assertEquals(emptyList(), history.all())
    }

    /** The user types on after the mic: nothing that isn't there is taken away. */
    @Test fun `cancelling leaves what was typed after it`() = live { box ->
        listen()
        say(box, "um ", "so ")
        box.insert(" x")
        pass(50)
        controller.dictation.cancel()
        assertText("um so x", box)
    }
}
