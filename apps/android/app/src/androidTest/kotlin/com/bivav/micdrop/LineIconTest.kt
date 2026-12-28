package com.bivav.micdrop

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** A line of 1.4 at any size, and only what is chosen is filled. The same as the iPhone's LineIconTests.swift. */
class LineIconTest {
    /** How much ink is on each point, from 0 to 1, row by row. */
    private class Ink(icon: LineIcon, val size: Float, val scale: Float = 4f, isChosen: Boolean = false, color: Int = Color.BLACK, opacity: Float = 1f) {
        val side = (size * scale).toInt()
        val values: List<Float>

        init {
            val picture = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
            LineDrawing(icon, Design.Size.iconStroke * scale, isChosen).draw(Canvas(picture), side.toFloat(), color, opacity)
            val points = IntArray(side * side).also { picture.getPixels(it, 0, side, 0, 0, side, side) }
            values = points.map { Color.alpha(it) / 255f }
        }

        val sum get() = values.sum() / (scale * scale)
        val edge get() = (0 until side).maxOf { maxOf(values[it], values[(side - 1) * side + it], values[it * side], values[it * side + side - 1]) }
        fun row(at: Float) = (at * scale).toInt().let { values.subList(it * side, (it + 1) * side) }
    }

    /** The two lines in the bin stand straight up: what a row across them holds is as wide as they are. */
    @Test fun itIsAsWideAtEverySize() {
        for (size in listOf(13f, 16f, 18f, 20f, 24f, 32f, 48f, 56f, 64f)) {
            val ink = Ink(LineIcon.TRASH_2, size, scale = 8f)
            val unit = size * 8 / 24
            val width = ink.row(at = size * 14 / 24).drop((7.5 * unit).toInt()).take((9 * unit).toInt()).sum() / 2 / 8
            assertTrue(abs(width - 1.4) < 0.03, "$width at $size")
        }
    }

    @Test fun nothingOfItIsCutOff() {
        for (icon in LineIcon.entries) for (size in listOf(14f, 16f, 20f, 24f, 56f)) {
            assertTrue(Ink(icon, size).sum > 5, "$icon was not drawn")
            assertTrue(Ink(icon, size).edge < 0.02, "$icon at $size")
            if (icon.canBeChosen) assertTrue(Ink(icon, size, isChosen = true).edge < 0.02, "$icon at $size, chosen")
        }
    }

    @Test fun onlyTheChosenOneIsFilled() {
        val some = LineIcon.entries.filter { it.canBeChosen }
        assertTrue(LineIcon.STAR in some && LineIcon.TRASH_2 !in some)
        for (icon in some) assertTrue(Ink(icon, 24f, isChosen = true).sum > 1.3 * Ink(icon, 24f).sum, "$icon")
    }

    /** Where lines cross it is no darker, also when it is see-through. */
    @Test fun itIsOneColour() {
        for (icon in LineIcon.entries) assertEquals(0.5f, Ink(icon, 24f, color = Color.argb(204, 0, 0, 0), opacity = 0.625f).values.max(), 0.01f, "$icon")
    }
}
