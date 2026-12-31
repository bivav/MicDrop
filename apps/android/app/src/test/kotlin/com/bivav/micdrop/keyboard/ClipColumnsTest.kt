package com.bivav.micdrop.keyboard

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class ClipColumnsTest {
    private val columns = ClipColumns(side = 4, gap = 8, uneven = 110)
    private fun card(id: String, height: Int) = ClipColumns.Entry(id) { height }
    private fun lefts() = columns.places.map { it.left == 4 }

    @Test fun `the next card goes where there is more room`() {
        columns.put(listOf(card("a", 100), card("b", 40), card("c", 40), card("d", 40)), 400)
        assertEquals(listOf(true, false, false, false), lefts())
        assertEquals(listOf(4, 4, 52, 100), columns.places.map { it.top })
        assertTrue(columns.places.all { it.right - it.left == 192 })
        assertEquals(148, columns.end)
    }

    @Test fun `a card stays in its column when another one goes`() {
        columns.put(listOf(card("a", 40), card("b", 60), card("c", 40), card("d", 40)), 400)
        val before = lefts()
        columns.put(listOf(card("b", 60), card("c", 40), card("d", 40)), 400)
        assertEquals(before.drop(1), lefts())
    }

    @Test fun `a column that is much shorter takes the next one all the same`() {
        columns.put(listOf(card("a", 40), card("b", 40), card("c", 40)), 400)
        columns.put(listOf(card("a", 200), card("c", 40)), 400) // both were on the left
        assertEquals(listOf(true, false), lefts())
    }

    @Test fun `a notice is as wide as both columns`() {
        columns.put(listOf(ClipColumns.Entry(null) { width -> width / 10 }, card("a", 40), card("b", 40)), 400)
        assertEquals(listOf(4, 51, 51), columns.places.map { it.top })
        assertEquals(396, columns.places.first().right)
    }
}
