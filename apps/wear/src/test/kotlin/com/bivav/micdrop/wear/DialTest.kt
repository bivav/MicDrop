package com.bivav.micdrop.wear

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class DialTest {
    @Test
    fun `it starts on Raw, the first`() {
        assertEquals(Option.RAW, Dial().picked)
    }

    @Test
    fun `turning the bezel on picks the next one, and stops at the last`() {
        val dial = Dial()
        assertTrue(dial.turn(1))
        assertEquals(Option.LANGUAGE, dial.picked)
        repeat(10) { dial.turn(1) }
        assertEquals(Option.USE_KEYS, dial.picked)
    }

    @Test
    fun `turning back past the first leaves the dial, for Mochi`() {
        val dial = Dial()
        dial.turn(1)
        assertTrue(dial.turn(-1))
        assertEquals(Option.RAW, dial.picked)
        assertFalse(dial.turn(-1))
        assertEquals(Option.RAW, dial.picked)
    }

    @Test
    fun `a tap on an icon picks it`() {
        val dial = Dial()
        dial.pick(Option.SPACE)
        assertEquals(Option.SPACE, dial.picked)
    }

    @Test
    fun `it opens on Raw again`() {
        val dial = Dial()
        dial.pick(Option.UNDO)
        dial.reset()
        assertEquals(Option.RAW, dial.picked)
    }
}
