package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.SettingsStore
import com.bivav.micdrop.core.WritingLanguage
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.WritingStyle.BALANCED
import com.bivav.micdrop.core.WritingStyle.POLISH
import com.bivav.micdrop.core.WritingStyle.RAW
import com.bivav.micdrop.core.generated.Strings
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Everything in one language, whatever was spoken: the dictation, the row and the three dots. And the names. */
class AlwaysInTest {
    private val said = "um malai bholi phone gara hai"
    private val answeredRaw = "Um, call me tomorrow, okay?"
    private val raw = "Um call me tomorrow okay?" // no commas, as in every Raw
    private val balanced = "Call me tomorrow, okay?"
    private val polished = "Give me a call tomorrow."
    private val Bench.row get() = shown.row

    private fun Bench.say(style: WritingStyle, vararg written: String, language: WritingLanguage? = WritingLanguage.ENGLISH) {
        settings { it.copy(style = style, writesIn = language) }
        transcript = said
        answers(*written)
        dictate()
        asked.clear()
    }

    private fun Bench.choose(way: WritingStyle) {
        controller.styles.choose(way)
        pass(10)
    }

    @Test fun `every style is in it, and so are the others`() {
        val texts = mapOf(RAW to raw, BALANCED to balanced, POLISH to polished)
        for (first in WritingStyle.entries) bench("Hi. ") { box ->
            say(first, if (first == RAW) answeredRaw else texts.getValue(first))
            assertText("Hi. ${texts[first]}", box)
            assertEquals(first, row?.way)
            for (way in WritingStyle.entries - first) {
                // Raw is only the dictation, the others the whole message
                answers(if (way == RAW) answeredRaw else "Hi. ${texts[way]}")
                choose(way)
                assertText("Hi. ${texts[way]}", box)
                assertTrue("Output language: ENGLISH," in sent.last(), sent.last())
                assertEquals(way == RAW, "Editing level: RAW" in sent.last())
            }
            asked.clear()
            for (way in WritingStyle.entries + WritingStyle.entries) {
                if (way == row?.way) continue
                choose(way)
                assertText("Hi. ${texts[way]}", box)
            }
            assertEquals(emptyList(), asked)
        }
    }

    @Test fun `Raw changes only the dictation`() = bench("yaar . Thik cha, $said") { box ->
        box.select(5)
        pass(50)
        say(BALANCED, balanced)
        answers(answeredRaw)
        choose(RAW)
        assertText("yaar $raw. Thik cha, $said", box)
        assertFalse("Thik cha" in sent.last(), "what was typed is not translated")
        choose(BALANCED)
        assertText("yaar $balanced. Thik cha, $said", box)
    }

    @Test fun `every language can be exchanged in the box`() {
        for ((language, one, two) in listOf(
            Triple(WritingLanguage.HINGLISH, "Kal call karna, theek hai?", "Kal call karna."), Triple(WritingLanguage.HINDI, "कल call करना, ठीक है?", "कल call करना।"),
            Triple(WritingLanguage.NEPALI, "भोलि call गर है, हुन्छ?", "भोलि call गर है।"),
            Triple(WritingLanguage.ROMANIZED_NEPALI, "Bholi call gara hai, huncha?", "Bholi call gara hai."),
            Triple(WritingLanguage.PUNJABI, "ਕੱਲ੍ਹ call ਕਰੀਂ, ਠੀਕ ਹੈ?", "ਕੱਲ੍ਹ call ਕਰੀਂ।"), Triple(WritingLanguage.KANNADA, "ನಾಳೆ call ಮಾಡು, ಆಯ್ತಾ?", "ನಾಳೆ call ಮಾಡು."),
            Triple(WritingLanguage.JAPANESE, "明日電話してね、いい？", "明日電話して。"),
        )) bench { box ->
            say(BALANCED, one, language = language)
            assertText(one, box)
            answers(two)
            choose(POLISH)
            assertText(two, box)
            choose(BALANCED)
            assertText(one, box)
        }
    }

    @Test fun `without a translation it types what was said, and says so`() = bench { box ->
        settings { it.copy(writesIn = WritingLanguage.ENGLISH) }
        transcript = said
        answer = { "" }
        dictate()
        assertEquals(said, box.text)
        assertEquals(Mic.Message(Strings.Message.cannotTranslate), mic)
        pass(3100)
        assertEquals(RAW, row?.way)
        answers(balanced)
        choose(BALANCED)
        assertText(balanced, box)
        // In the language it was said in, there is nothing to say
        settings { it.copy(writesIn = null) }
        answer = { "" }
        dictate()
        assertEquals(Mic.Idle, mic)
    }

    @Test fun `typed text stays in its own language`() = bench { _ ->
        settings { it.copy(writesIn = WritingLanguage.KANNADA) }
        type("malai bholi phone gara hai")
        controller.openStyles()
        assertNull(row?.script)
        answers("Malai bholi phone gara hai.")
        choose(POLISH)
        assertFalse("Output language" in sent.last())
        assertTrue("Never translate" in sent.last(), sent.last())
    }

    /** Words that go in while they are said would be in the wrong language. */
    @Test fun `nothing is typed while it is said`() = bench { box ->
        settings { it.copy(style = RAW, typesRawLive = true, writesIn = WritingLanguage.ENGLISH) }
        transcript = said
        answers(answeredRaw)
        dictate()
        assertEquals(0, line.opened)
        assertText(raw, box)
    }

    @Test fun `the names go with what is said`() = bench { box ->
        settings { it.copy(names = listOf("Lumbini")) }
        answers("Lumbini is open.", "Open: Lumbini.")
        dictate()
        assertText("Lumbini is open.", box)
        assertTrue("Lumbini" in sent.last() && "often says these names" in sent.last())
        choose(RAW)
        answers("Lumbini, open.")
        styles(RAW)
        choose(POLISH)
        assertTrue("often says these names" in sent.last(), sent.last())
        settings { it.copy(style = RAW, typesRawLive = true) }
        controller.dictation.tapMic()
        pass(500)
        assertEquals(listOf("Mic drop", "Mike dropped", "Lumbini"), lineNames)
    }

    /** A new dictation, written as [style] first. */
    private fun Bench.styles(style: WritingStyle) {
        controller.styles.close()
        settings { it.copy(style = style) }
        dictate()
    }

    // The three dots

    @Test fun `the menu says what is chosen, and a choice is kept`() = bench { _ ->
        val others = SettingsStore(folder).load()
        for (language in WritingLanguage.entries + null) {
            controller.openMenu()
            assertFalse(assertNotNull(shown.menu).showsLanguages)
            controller.showLanguages()
            assertTrue(assertNotNull(shown.menu).showsLanguages)
            controller.write(language)
            assertNull(shown.menu)
            assertEquals(language, shown.writesIn)
            assertEquals(others.copy(writesIn = language), SettingsStore(folder).load())
        }
    }

    @Test fun `it is what the app's Settings say`() = bench { _ ->
        assertNull(shown.writesIn)
        settings { it.copy(writesIn = WritingLanguage.KANNADA) }
        assertEquals(WritingLanguage.KANNADA, shown.writesIn)
    }

    @Test fun `the languages close with the menu`() = bench { _ ->
        controller.showLanguages()
        assertNull(shown.menu)
        controller.openMenu()
        controller.showLanguages()
        controller.closeMenu()
        controller.openMenu()
        assertFalse(assertNotNull(shown.menu).showsLanguages)
    }
}
