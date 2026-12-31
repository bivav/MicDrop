package com.bivav.micdrop.app

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class PageClockTest {
    private var moved = 0
    private var clock = newClock()

    private fun newClock() = PageClock().apply { onMove = { moved++ } }

    /** One second. The screen can show something every [screen] ms, and Mochi has a new picture every [mochi] ms, [late] ms after that. */
    private fun second(screen: Int = 16, mochi: Int? = null, late: Int = 0) {
        for (ms in 1000 until 2000) {
            if (mochi != null && ms % mochi == late % mochi) clock.mochiIsDrawn(ms / 1000.0)
            if (ms % screen == 0) clock.screenIsReady(ms / 1000.0)
        }
    }

    @Test fun `the page moves only when Mochi has a new picture, however late it is`() {
        for (late in 0..32) {
            moved = 0
            clock = newClock()
            second(mochi = 33, late = late)
            assertTrue(moved in 29..32, "$late ms late, it moves $moved times")
        }
    }

    @Test fun `while Mochi falls, the page goes on as before`() {
        second(mochi = 16)
        assertTrue(moved in 28..36, "$moved times")
    }

    @Test fun `where Mochi can't be drawn, the page moves by itself`() {
        second()
        assertTrue(moved in 14..30, "$moved times")
    }

    @Test fun `it says how long it was, and after a pause no jump`() {
        var passed = 0.0
        clock.onMove = { passed = it }
        clock.mochiIsDrawn(1.0)
        clock.mochiIsDrawn(1.033)
        assertEquals(0.033, passed, 0.0001)
        clock.mochiIsDrawn(9.0)
        assertEquals(0.05, passed, 0.0001)
        assertEquals(9.0, clock.time)
    }
}
