package com.bivav.micdrop

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Path
import android.graphics.Region
import androidx.test.platform.app.InstrumentationRegistry
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.keyboard.Look
import com.bivav.micdrop.keyboard.StyleDrop
import com.bivav.micdrop.keyboard.StyleRow
import com.bivav.micdrop.keyboard.TextBox
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** The glass of the row, at chosen moments: how many pieces it is, and where. Everything in dp. */
class StyleDropTest {
    private val look = Look(InstrumentationRegistry.getInstrumentation().targetContext)
    private val closed = StyleDrop.Places(pillWidth = look.px(100f), pillWord = look.px(30f), star = look.px(200f))
    private val bitmap = Bitmap.createBitmap(look.round(400f), look.round(Design.Size.stripMic), Bitmap.Config.ARGB_8888)
    private var ended = 0
    private val drop = StyleDrop(look) {}

    private fun row(way: WritingStyle?, versions: Int = 1) = StyleRow(
        "", "", way = way, versions = if (way == null) emptyMap() else mapOf(way to List(versions) { "" }), place = TextBox.Place(0, "", ""),
    )

    /** From where to where each piece goes, along the middle. */
    private fun pieces(now: Long): List<ClosedFloatingPointRange<Float>> {
        drop.draw(Canvas(bitmap), now, closed)
        val region = Region().apply { setPath(Path(drop.shape), Region(0, 0, bitmap.width, bitmap.height)) }
        val inside = (0 until bitmap.width).filter { region.contains(it, bitmap.height / 2) }
        val starts = inside.filter { it - 1 !in inside }
        val ends = inside.filter { it + 1 !in inside }
        return starts.zip(ends) { a, b -> (drop.left + a) / look.px(1f)..(drop.left + b + 1) / look.px(1f) }
    }

    private fun assertNear(expected: Float, actual: Float) = assertTrue(kotlin.math.abs(expected - actual) < 1.5f, "$actual is not $expected")

    @Test fun theStarBecomesTheRowAndBack() {
        drop.show(row(null), WritingStyle.POLISH, moves = false)
        drop.opens(StyleDrop.Closed.STAR, moves = true)
        val star = pieces(1000).single()
        assertNear(200f, star.start)
        assertNear(200f + Design.Size.stripMic, star.endInclusive)

        val soon = pieces(1080)
        assertTrue(soon.first().start in 1f..199f, "on its way to the left: $soon")
        assertTrue(soon.last().endInclusive - soon.first().start > Design.Size.stripMic + 5, "wider: $soon")

        val open = pieces(3000)
        assertEquals(4, open.size, "$open")
        assertNear(0f, open.first().start)
        for ((a, b) in open.zipWithNext()) assertNear(Design.Size.chipGap, b.start - a.endInclusive)

        drop.closes(StyleDrop.Closed.STAR, moves = true) { ended++ }
        pieces(4000)
        assertEquals(0, ended)
        pieces(6000)
        assertEquals(1, ended)
        assertTrue(!drop.isThere)
    }

    @Test fun thePillBecomesTheRow() {
        drop.show(row(WritingStyle.BALANCED), WritingStyle.BALANCED, moves = false)
        drop.opens(StyleDrop.Closed.PILL, moves = true)
        val pill = pieces(1000).single()
        assertNear(0f, pill.start)
        assertNear(100f, pill.endInclusive)
        assertEquals(4, pieces(3000).size)
    }

    @Test fun whatIsChosenFlowsToTheNext() {
        drop.show(row(WritingStyle.RAW), WritingStyle.RAW, moves = false)
        drop.opens(null, moves = false)
        pieces(1000)
        val raw = drop.mark
        drop.show(row(WritingStyle.POLISH), WritingStyle.POLISH, moves = true)
        pieces(2000)
        assertEquals(raw, drop.mark)
        pieces(2120)
        val between = drop.mark
        assertTrue(between.right - raw.right > between.left - raw.left, "its front goes first: $between")
        pieces(4000)
        assertTrue(drop.mark.left > between.left)
        assertNear(drop.width / look.px(1f), drop.mark.right / look.px(1f))
    }

    @Test fun isThereAtOnceWithoutAnimations() {
        drop.show(row(WritingStyle.POLISH, versions = 2), WritingStyle.POLISH, moves = false)
        drop.opens(StyleDrop.Closed.STAR, moves = false)
        assertEquals(4, pieces(1000).size)
        drop.closes(StyleDrop.Closed.STAR, moves = false) { ended++ }
        assertEquals(1, ended)
        assertTrue(!drop.isThere)
    }
}
