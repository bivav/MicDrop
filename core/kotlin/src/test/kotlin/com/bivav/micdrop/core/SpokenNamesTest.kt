package com.bivav.micdrop.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class SpokenNamesTest {
    private val many = List(150) { "Name $it" }

    @Test fun whatIsTypedBecomesNames() {
        assertEquals(listOf("Lumbini"), SpokenNames.adding("Lumbini", emptyList()))
        assertEquals(listOf("Patan", "Mochi", "Bhaktapur", "Lumbini"), SpokenNames.adding("  Patan , Mochi\nBhaktapur\n\n", listOf("Lumbini")))
        assertEquals(listOf("Lumbini"), SpokenNames.adding(" , \n", listOf("Lumbini")))
        // Typed again, the new spelling counts, in the same place
        assertEquals(listOf("Mochi", "LUMBINI"), SpokenNames.adding("LUMBINI", listOf("Mochi", "Lumbini")))
    }

    /** OpenAI refuses the whole request over one of these letters. */
    @Test fun nothingIsSentThatOpenAIRefuses() {
        assertEquals(listOf("bLumbini/b", "a b", "lumbini b", "Lumbini"), SpokenNames.clean(listOf("<b>Lumbini</b>", "a\r\nb", " ", "lumbini b", "Lumbini", "LUMBINI")))
        assertEquals(SpokenNames.LONGEST, SpokenNames.clean(listOf("x".repeat(200))).single().length)
        // A letter with its vowel signs is one, and never cut in two
        assertEquals("नि".repeat(SpokenNames.LONGEST), SpokenNames.clean(listOf("नि".repeat(200))).single())
        assertEquals(many.take(SpokenNames.MOST), SpokenNames.clean(many))
        val full = many.take(SpokenNames.MOST)
        assertEquals(full, SpokenNames.adding("One more", full))
    }

    /** A list that is pasted can be longer than the room there is. Nothing of it goes without a word. */
    @Test fun whatHasNoRoomIsLeft() {
        val typed = "Patan, Mochi\n name 3 ,Bhaktapur, <>,Lumbini"
        val all = SpokenNames.adding(typed, many.take(98))
        assertEquals(SpokenNames.MOST, all.size)
        assertEquals(listOf("Patan", "Mochi"), all.take(2))
        assertEquals("Bhaktapur, Lumbini", SpokenNames.left(typed, all))
        assertEquals("", SpokenNames.left(typed, SpokenNames.adding(typed, emptyList())))
        assertEquals("", SpokenNames.left(" , \n", emptyList()))
        val pasted = many.joinToString(",")
        assertEquals(50, SpokenNames.left(pasted, SpokenNames.adding(pasted, emptyList())).split(",").size)
    }

    @Test fun aPromptOnlyChangesWithNames() {
        assertEquals("PROMPT", SpokenNames.told("PROMPT", emptyList()))
        val told = SpokenNames.told("PROMPT\n", listOf("Lumbini", "Mochi"))
        assertTrue(told.startsWith("PROMPT\n") && "Lumbini, Mochi" in told && "{names}" !in told)
    }

    /** In every style, with the user's own prompt, and in another language. */
    @Test fun everyDictationIsToldTheNames() {
        for (style in WritingStyle.entries) for ((custom, language) in listOf("" to null, "MINE" to null, "" to WritingLanguage.HINDI)) for (isRaw in listOf(false, true)) {
            val plain = AppSettings(style, custom, writesIn = language)
            val prompt = plain.copy(names = listOf("Lumbini")).prompt(null, isRaw)
            assertEquals(SpokenNames.told(plain.prompt(null, isRaw), listOf("Lumbini")), prompt)
            assertTrue("Lumbini" in prompt)
        }
    }
}
