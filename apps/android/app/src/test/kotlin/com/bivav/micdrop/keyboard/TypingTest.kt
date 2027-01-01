package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.LearnedWordsStore
import com.bivav.micdrop.core.Point
import com.bivav.micdrop.core.ShiftState
import com.bivav.micdrop.core.SuggestionRanker
import com.bivav.micdrop.core.SwipeLayout
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class TypingTest {
    private val Bench.shift get() = controller.state.keys.value.shift

    @Test fun `a sentence starts with a capital, and so does the next`() = bench { box ->
        type("hi")
        typing.type(".")
        type(" you")
        assertText("Hi. You", box)
    }

    @Test fun `typing never waits for the app`() = bench { box ->
        type("hello")
        pass(1000)
        val reads = box.reads
        typing.type("a")
        assertEquals(reads, box.reads)
    }

    @Test fun `two quick spaces end the sentence, two slow ones don't`() = bench { box ->
        type("ok")
        typing.space(); pass(200); typing.space()
        assertText("Ok. ", box)
        type("so")
        typing.space(); pass(700); typing.space()
        assertText("Ok. So  ", box)
    }

    @Test fun `shift, caps lock and holding shift`() = bench("x ") { box ->
        assertEquals(ShiftState.OFF, shift)
        typing.tapShift()
        type("ab")
        typing.tapShift(); pass(100); typing.tapShift()
        type("cd")
        typing.tapShift()
        type("e")
        pass(400)
        typing.tapShift(); typing.holdShift()
        type("fg")
        typing.releaseShift()
        type("h")
        assertText("x AbCDeFGh", box)
    }

    @Test fun `boxes that want no capitals get none`() = bench(kind = BoxKind(capitalizes = false)) { box ->
        type("hi")
        assertText("hi", box)
    }

    @Test fun `delete takes whole characters`() = bench("a👍🏽नि🇳🇵") { box ->
        typing.backspace()
        assertText("a👍🏽नि", box)
        typing.backspace(); typing.backspace()
        assertText("a👍🏽", box)
        typing.backspace()
        assertText("a", box)
    }

    @Test fun `holding delete repeats, then takes words, then stops`() = bench("one two three four five six seven eight nine ten eleven twelve thirteen") { box ->
        typing.startDeleting()
        assertEquals("one two three four five six seven eight nine ten eleven twelve thirtee", box.text)
        pass(380)
        assertEquals(70, box.text.length)
        pass(600)
        assertTrue(box.text.length in 60..64, box.text)
        pass(3000)
        assertEquals("", box.text)
    }

    @Test fun `delete removes a selection`() = bench("keep this") { box ->
        box.select(4, 9)
        pass(50)
        typing.backspace()
        assertText("keep", box)
    }

    @Test fun `a box that says nothing still gets keys, and nothing unseen is deleted`() = bench { _ ->
        val box = PretendBox("secret text").apply { isSilent = true }
        go(box)
        type("ab")
        typing.backspace()
        assertText("secret textA", box)
        typing.deleteWord()
        assertText("secret text", box)
        controller.fix()
        assertTrue(asked.isEmpty())
    }

    @Test fun `a password is never read, suggested or learned`() = bench { _ ->
        val box = PretendBox()
        go(box, BoxKind(holdsWriting = false, suggests = false, isPrivate = true, isPassword = true, capitalizes = false))
        type("hunter")
        assertEquals(0, box.reads)
        assertTrue(suggestions.isEmpty())
        assertTrue(mic is Mic.NeedsSetup)
        typing.backspace()
        assertText("hunte", box)
        box.send()
        controller.closed()
        pass(100)
        assertEquals(0, learned.count)
    }

    @Test fun `words are learned when the message is sent, but not in private boxes`() = bench { box ->
        type("timi kasto")
        box.send()
        pass(100)
        assertEquals(2, learned.count)
        go(PretendBox(), BoxKind(isPrivate = true))
        type("hidden words ")
        controller.closed()
        pass(100)
        assertEquals(2, learned.count)
    }

    @Test fun `half a word isn't learned when moving to another box`() = bench { _ ->
        type("timi kast")
        go(PretendBox())
        pass(100)
        assertEquals("timi", learned.written("timi"))
        assertEquals(1, learned.count)
    }

    @Test fun `a picked suggestion brings its space, which punctuation replaces and space uses`() = bench("I ") { box ->
        type("tomorr")
        assertEquals("tomorrow", suggestions.first())
        typing.pickSuggestion("tomorrow")
        assertText("I tomorrow ", box)
        typing.space()
        assertText("I tomorrow ", box)
        type("tomorr")
        typing.pickSuggestion("tomorrow")
        typing.type(",")
        assertText("I tomorrow tomorrow,", box)
    }

    /** The phone's personal dictionary is read when the keyboard opens. */
    private fun Bench.shortcuts(vararg all: Shortcut) {
        shortcuts = all.toList()
        controller.opened()
        pass(1)
    }

    @Test fun `a text shortcut offers what it stands for first, and is never typed by itself`() = bench("I'm ") { box ->
        shortcuts(Shortcut("omw", "On my way!"))
        type("omw")
        assertEquals("On my way!", suggestions.first())
        assertTrue(suggestions.size <= SuggestionRanker.LIMIT)
        assertText("I'm omw", box)
        typing.pickSuggestion("On my way!")
        assertText("I'm On my way! ", box)
    }

    @Test fun `a text shortcut has to be typed whole`() = bench("I'm ") { _ ->
        shortcuts(Shortcut("omw", "On my way!"))
        type("om")
        assertTrue("On my way!" !in suggestions)
        type("wx")
        assertTrue("On my way!" !in suggestions)
    }

    @Test fun `a word of the personal dictionary is finished with its capitals`() = bench("ask ") { _ ->
        type("kesa")
        assertTrue("Kesang" !in suggestions)
        typing.space()
        shortcuts(Shortcut("Kesang", "Kesang"))
        type("kesa")
        assertTrue("Kesang" in suggestions, "$suggestions")
    }

    @Test fun `a word of the personal dictionary can be swiped`() = bench("ask ") { box ->
        shortcuts(Shortcut("Kesang", "Kesang"))
        swipe("kesang")
        assertText("ask Kesang ", box)
    }

    @Test fun `a shortcut that was deleted is gone the next time the keyboard opens`() = bench("I'm ") { _ ->
        shortcuts(Shortcut("omw", "On my way!"))
        shortcuts()
        type("omw")
        assertTrue("On my way!" !in suggestions)
    }

    @Test fun `a word of the Dictionary is finished as it is spelled there`() = bench("ask ") { _ ->
        type("pashup")
        assertTrue("Pashupatinath" !in suggestions)
        typing.space()
        settings { it.copy(names = listOf("Pashupatinath Temple")) }
        type("pashup")
        assertTrue("Pashupatinath" in suggestions, "$suggestions")
        settings { it.copy(names = emptyList()) }
        typing.space()
        type("pashup")
        assertTrue("Pashupatinath" !in suggestions)
    }

    @Test fun `a word of the Dictionary can be swiped, also when another spelling was learned`() = bench("ask ") { box ->
        LearnedWordsStore(folder).apply { repeat(3) { learn("ask kesang now", isComplete = true) } }
        settings { it.copy(names = listOf("KeSang")) }
        swipe("kesang")
        assertText("ask KeSang ", box)
    }

    @Test fun `a word deleted in the Dictionary is no longer suggested`() = bench("ask ") { _ ->
        val store = LearnedWordsStore(folder).apply { repeat(3) { learn("ask pashupati now", isComplete = true) } }
        settings { it }
        type("pashu")
        assertTrue("pashupati" in suggestions, "$suggestions")
        store.change { it.removing("pashupati") }
        settings { it }
        type("p")
        assertTrue("pashupati" !in suggestions, "$suggestions")
    }

    @Test fun `no suggestions once the cursor moves away or text is selected`() = bench { box ->
        type("hell")
        assertTrue(suggestions.isNotEmpty())
        box.select(0, 4)
        pass(50)
        assertTrue(suggestions.isEmpty())
    }

    @Test fun `an app that changes what is typed is believed`() = bench { box ->
        box.changes = { it.uppercase() }
        type("ab")
        pass(400)
        typing.type("c")
        assertEquals("ABC", box.text)
        typing.backspace()
        assertText("AB", box)
    }

    // Swiping

    private val letters = listOf("qwertyuiop" to 0f, "asdfghjkl" to 0.5f, "zxcvbnm" to 1.5f).flatMapIndexed { row, (keys, inset) ->
        keys.mapIndexed { i, c -> c to Point(i + inset + 0.5f, row * 1.4f + 0.7f) }
    }.toMap()

    private fun Bench.swipe(word: String) {
        val stops = word.map(letters::getValue)
        val points = stops.zipWithNext().flatMap { (a, b) -> (0..9).map { Point(a.x + (b.x - a.x) * it / 10, a.y + (b.y - a.y) * it / 10) } } + stops.last()
        typing.swiping.begin(SwipeLayout(('a'..'z').map(letters::getValue)))
        val path = Swiping.Path(points, points.indices.map { it * 0.012 })
        typing.swiping.move(path)
        pass(200)
        typing.swiping.end(path)
        pass(50)
    }

    @Test fun `swiped words get their spaces and capital`() = bench { box ->
        swipe("hello")
        swipe("there")
        typing.type(".")
        swipe("good")
        assertText("Hello there. Good ", box)
    }

    @Test fun `another word can be picked, and delete takes the whole word back`() = bench { box ->
        swipe("hello")
        val other = suggestions.first()
        typing.pickSuggestion(other)
        assertText("$other ", box)
        assertTrue("Hello" in suggestions)
        typing.backspace()
        assertText("", box)
        assertTrue(suggestions.isNotEmpty())
        typing.pickSuggestion("Hello")
        assertText("Hello ", box)
    }

    @Test fun `space after a swiped word is the one it came with`() = bench { box ->
        swipe("hello")
        typing.space()
        type("a")
        assertText("Hello a", box)
        typing.backspace()
        assertText("Hello ", box)
    }

    @Test fun `no swiping where words don't belong, or when it is off`() = bench { _ ->
        assertTrue(typing.swiping.isPossible)
        settings { it.copy(swipeTyping = false) }
        assertFalse(typing.swiping.isPossible)
        settings { it.copy(swipeTyping = true) }
        go(PretendBox(), BoxKind(holdsWriting = false))
        assertFalse(typing.swiping.isPossible)
    }

    // Emoji and return

    @Test fun `emoji search types the query, and picked emoji go to the app`() = bench("x") { box ->
        controller.showEmoji()
        controller.searchEmoji()
        type("party")
        assertEquals("party", controller.state.emojiQuery.value)
        controller.typeEmoji("🎉")
        assertText("x🎉", box)
        controller.returnKey()
        assertEquals(Screen.EMOJI, screen)
        assertEquals("", controller.state.emojiQuery.value)
        assertEquals(listOf("🎉"), controller.emojiHistory.recents)
        controller.hideEmoji()
        assertEquals(Screen.KEYS, screen)
    }

    @Test fun `a box for numbers opens on the numbers, and the next one on the letters`() = bench { box ->
        val number = PretendBox()
        go(number, numbers)
        assertEquals(1, controller.state.keys.value.page)
        controller.typing.showPage(0)
        type("a")
        assertEquals(0, controller.state.keys.value.page) // left as the user picked it
        go(number, numbers)
        assertEquals(1, controller.state.keys.value.page)
        go(box)
        assertEquals(0, controller.state.keys.value.page)
        restart(number, numbers) // on the same web page
        assertEquals(1, controller.state.keys.value.page)
        restart(number, numbers.copy(returnActs = true)) // some apps do this after every digit
        assertEquals(1, controller.state.keys.value.page)
        restart(box)
        assertEquals(0, controller.state.keys.value.page)
    }

    private val numbers = BoxKind(holdsWriting = false, suggests = false, capitalizes = false, isNumeric = true)

    @Test fun `return sends where the box says so, and starts a line elsewhere`() = bench("a") { box ->
        controller.returnKey()
        assertText("a\n", box)
        val chat = PretendBox("b")
        go(chat, BoxKind(returnActs = true))
        controller.returnKey()
        assertText("b", chat)
        assertEquals(1, chat.returns)
    }
}
