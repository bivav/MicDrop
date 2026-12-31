package com.bivav.micdrop.app

import com.bivav.micdrop.core.WritingStyle
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class StageTest {
    @Test fun everyStyleReadsAsItsSentence() {
        for (style in WritingStyle.entries) {
            val said = Sentence.words.filter { style in it.orders }.sortedBy { it.orders[style] }.joinToString(" ") { it.texts.getValue(style) }
            assertEquals(style.example, said)
        }
    }

    @Test fun wordsThatStayAreTheSameWordAndThoseLeftOutHaveAPlace() {
        val files = Sentence.words.single { it.texts[WritingStyle.RAW] == "files" }
        assertEquals(WritingStyle.entries.toSet(), files.orders.keys)
        assertEquals("yesterday's", Sentence.words.single { it.texts[WritingStyle.RAW] == "yesterday" }.texts[WritingStyle.POLISH])
        assertEquals("Could", Sentence.words.single { it.texts[WritingStyle.RAW] == "can" }.texts[WritingStyle.POLISH])
        val left = Sentence.words.filter { it.orders.size < WritingStyle.entries.size }
        assertEquals(left.indices.toList(), left.mapNotNull { it.spot }.sorted())
        assertEquals(setOf("um", "so"), left.filter { it.spot!! < 2 }.map { it.texts[WritingStyle.RAW] }.toSet())
    }

    @Test fun linesAreInTheMiddleAndNeverTooWide() {
        val at = lines(widths = listOf(100f, 50f, 80f, 120f), space = 10f, high = 40f, wide = 250f, room = 200f)
        assertEquals(listOf(70f, 100f, 160f).size, at.count { it.y == at[0].y }, "three fit beside each other")
        assertEquals(125f, (at[0].x - 50 + at[2].x + 40) / 2)
        assertEquals(125f, at[3].x)
        assertEquals(listOf(80f, 120f), at.map { it.y }.distinct())
        assertTrue(lines(listOf(900f), 10f, 40f, 250f, 200f).single().x == 125f) // too wide for any line
    }

    private fun turn(tilt: Turning, across: Double, down: Double, seconds: Double) = repeat((seconds * 60).toInt()) {
        tilt.step(across, down, 1.0 / 60)
        tilt.show(1.0 / 60)
    }

    @Test fun thingsMoveWithThePhoneAndGoBack() {
        val tilt = Turning()
        turn(tilt, 1.5, 0.0, 0.3)
        assertTrue(tilt.x > 0.4)
        assertEquals(0f, tilt.y)
        turn(tilt, 0.0, 0.0, 12.0)
        assertTrue(abs(tilt.x) < 0.02, "held still, it doesn't go back: ${tilt.x}")
        turn(tilt, 50.0, -50.0, 2.0)
        assertTrue(tilt.x in 0.8f..1f && tilt.y in -1f..-0.8f)
    }

    private val ready = AppModel.Setup(isTurnedOn = true, isChosen = true, hasMicrophone = true, key = "sk-…made")

    @Test fun oneThingAtATime() {
        assertEquals(Step.KEYBOARD, AppModel.Setup().next)
        assertEquals(Step.MICROPHONE, AppModel.Setup(isTurnedOn = true, isChosen = true, key = "sk-…made").next)
        assertEquals(Step.KEY, AppModel.Setup(isTurnedOn = true, isChosen = true, hasMicrophone = true).next)
        assertEquals(Step.CHOOSE, AppModel.Setup(isTurnedOn = true, hasMicrophone = true, key = "sk-…made").next)
        assertNull(ready.next)
    }

    @Test fun aRefusedKeyIsStillTheNextStep() {
        val refused = AppModel.Setup(isTurnedOn = true, isChosen = true, hasMicrophone = true, key = "sk-…made", keyProblem = "No credit")
        assertEquals(Step.KEY, refused.next)
        assertEquals(false, refused.isDone(Step.KEY))
    }
}
