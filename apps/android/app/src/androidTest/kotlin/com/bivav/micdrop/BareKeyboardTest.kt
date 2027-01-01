package com.bivav.micdrop

import com.bivav.micdrop.TryActivity.Box
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import kotlin.math.abs
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import org.junit.Rule

/** The real keyboard without keys: only its bar, as tall as that, and as much taller as something needs for as long as it is there. */
class BareKeyboardTest {
    @get:Rule val phone = Phone()

    private val tall = Design.Size.strip + Design.Size.keyRows * Design.Size.keyRow

    @BeforeTest fun turnOn() {
        app.settings.update { it.copy(withoutKeys = true) }
    }

    private fun open() {
        phone.open(Box.MESSAGE, key = Strings.Key.allKeys)
        assertHeight(Design.Size.bareKeyboard)
    }

    private fun assertHeight(expected: Float) {
        phone.eventually({ "it is ${phone.keyboardHeight} and not $expected high" }) { abs(phone.keyboardHeight - expected) < 1 }
        phone.waitForItsPlace()
    }

    @Test fun onlyTheBarIsThere() {
        open()
        for (name in listOf(Strings.Strip.rewrite, Strings.Strip.more, Strings.Key.returnKey, Strings.Key.delete, Strings.Voice.dictate)) phone.find(name)
        assertFalse(phone.shows("space") || phone.shows("q") || phone.shows("Q"))
    }

    @Test fun returnAndDeleteAreInIt() {
        open()
        phone.dictate(3000)
        phone.assertText("Hello there.")
        phone.tap(Strings.Key.delete)
        phone.assertText("Hello there")
        phone.find(Strings.Key.returnKey) // the row has gone
        phone.tap(Strings.Key.returnKey)
        phone.assertText("Hello there\n")
        phone.tap(Strings.Key.delete, hold = 2500)
        phone.assertText("")
    }

    @Test fun allTheKeysAreOneTapAway() {
        open()
        repeat(2) {
            phone.tap(Strings.Key.allKeys)
            assertHeight(tall)
            phone.find("space")
            assertFalse(phone.shows(Strings.Key.returnKey) && phone.frameOf(Strings.Key.returnKey).top < phone.frameOf("space").top, "that one is a key now")
            phone.tap(Strings.Key.allKeys)
            assertHeight(Design.Size.bareKeyboard)
            assertFalse(phone.shows("space"))
        }
        phone.tap(Strings.Key.allKeys)
        assertHeight(tall) // or the keys are still on their way
        phone.type("hi")
        phone.assertText("Hi")
        phone.hideKeyboard()
        phone.open(Box.MESSAGE, key = Strings.Key.allKeys)
        assertHeight(Design.Size.bareKeyboard)
    }

    /** That button was still in the bar, but did nothing. */
    @Test fun theSameButtonPutsTheEmojiAway() {
        open()
        phone.tap(Strings.Key.allKeys)
        phone.tap(Strings.Key.emoji)
        phone.find(Strings.Key.letters)
        phone.tap(Strings.Key.allKeys)
        assertHeight(Design.Size.bareKeyboard)
        assertFalse(phone.shows(Strings.Key.letters))
    }

    @Test fun theMenuOpensUpwardsAndTheBarStays() {
        open()
        val mic = phone.frameOf(Strings.Voice.dictate)
        phone.tap(Strings.Strip.more)
        phone.eventually({ "it stays ${phone.keyboardHeight} high" }) { phone.keyboardHeight > 200 }
        phone.waitForItsPlace()
        assertTrue(phone.frameOf(Strings.Strip.fixSpoken).bottom < mic.top, "it opens upwards")
        phone.frameOf(Strings.Strip.settings) // the last of them is there too
        assertEquals(mic.top, phone.frameOf(Strings.Voice.dictate).top, "the bar moves")
        phone.tap(Strings.Clipboard.title)
        assertHeight(tall)
        phone.tap(Strings.Clipboard.close)
        assertHeight(Design.Size.bareKeyboard)
        assertEquals(mic.top, phone.frameOf(Strings.Voice.dictate).top)
    }

    /** The mic is off there. */
    @Test fun aPasswordHasAllTheKeys() {
        phone.open(Box.PASSWORD)
        assertHeight(tall)
        assertFalse(phone.shows(Strings.Key.allKeys))
    }
}
