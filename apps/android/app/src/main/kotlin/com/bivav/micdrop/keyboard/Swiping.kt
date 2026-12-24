package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.Point
import com.bivav.micdrop.core.ShiftState
import com.bivav.micdrop.core.SuggestionRanker
import com.bivav.micdrop.core.SwipeDecoder
import com.bivav.micdrop.core.SwipeLayout
import com.bivav.micdrop.core.TypingContext
import com.bivav.micdrop.core.TypingRules
import com.bivav.micdrop.core.familiarity
import com.bivav.micdrop.core.generated.Design
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Typing a word by sliding over its letters, and swapping or taking back the word just swiped. */
class Swiping(
    private val box: TextBox,
    private val state: KeyboardState,
    private val words: WordSuggester,
    private val scope: CoroutineScope,
    private val background: CoroutineDispatcher,
    private val feedback: Feedback,
    private val typing: Typing,
) {
    /** The finger's way so far, in key widths and seconds. */
    class Path(val points: List<Point>, val times: List<Double>)

    private class Swipe(
        val decoder: SwipeDecoder,
        val shift: ShiftState,
        /** The text it goes after. */
        val before: String,
        /** Whether the strip showed suggestions before it. */
        val wasTyping: Boolean,
    ) {
        /** The word before it, lowercased. */
        val previous = TypingContext(before).previous
        var path = Path(emptyList(), emptyList())
        var preview: Job? = null
    }

    private data class Swiped(
        /** Spaces that went in around it. */
        val lead: String,
        val tail: String,
        /** Empty once backspace took it back. The others stay on offer. */
        val word: String,
        /** Best first. */
        val others: List<String>,
        /** The place right after the change. */
        val place: TextBox.Place? = null,
    ) {
        val inserted: String get() = if (word.isEmpty()) "" else lead + word + tail
    }

    private var swipe: Swipe? = null
    private var swiped: Swiped? = null

    /** What the user's own words mean for a swipe, read when one begins. */
    private var habits: WordSuggester.Habits? = null

    /** From the settings. */
    var isOn = true
    val isSwiping: Boolean get() = swipe != null

    /** A finger that starts on a letter now may swipe. */
    val isPossible: Boolean
        get() = isOn && state.keys.value.page == 0 && state.screen.value == Screen.KEYS && box.kind.holdsWriting && box.isReadable

    suspend fun prepare() {
        habits = words.habits()
    }

    /** [layout]: where the letters are, in the same coordinates as the path. */
    fun begin(layout: SwipeLayout) {
        val lead = spaceAfter(box.before)
        val before = box.before + lead
        swipe = Swipe(SwipeDecoder(words.list, layout), typing.shiftForSwipe(before, lead.isNotEmpty()), before,
            wasTyping = state.status.value.isTyping)
        // The strip makes room for the words.
        state.status.value = state.status.value.copy(isTyping = true)
        state.suggestions.value = emptyList()
        typing.updateSuggestions()
        scope.launch { prepare() }
    }

    fun move(path: Path) {
        val swipe = swipe ?: return
        swipe.path = path
        if (swipe.preview?.isActive != true) swipe.preview = scope.launch { preview(swipe) }
    }

    /** Shows the words so far, again and again while the finger moves or rests: a pause can change the word too. */
    private suspend fun preview(swipe: Swipe) {
        var restedSince = 0L
        while (true) {
            val path = swipe.path
            val rested = path.withRest(restedSince)
            val found = withContext(background) { words(swipe, rested) }
            state.suggestions.value = found.take(SuggestionRanker.LIMIT)
            delay(PREVIEW_EVERY)
            restedSince = if (swipe.path === path) restedSince + PREVIEW_EVERY else 0
            // Resting longer changes nothing more. The next move starts this again.
            if (restedSince >= Design.Time.longestRest) return
        }
    }

    private fun Path.withRest(rest: Long) =
        if (rest == 0L || points.isEmpty()) this else Path(points + points.last(), times + (times.last() + rest / 1000.0))

    /** Nothing is typed. */
    fun cancel() {
        val swipe = swipe ?: return
        swipe.preview?.cancel()
        this.swipe = null
        state.status.value = state.status.value.copy(isTyping = swipe.wasTyping)
        typing.updateSuggestions()
    }

    /**
     * The finger lifted: types the likeliest word, with a space after it. Done at once, so that a key tapped right after
     * can't get in before it.
     */
    fun end(path: Path) {
        val swipe = swipe ?: return
        val found = words(swipe, path)
        if (found.isEmpty()) return cancel()
        swipe.preview?.cancel()
        this.swipe = null
        typing.onEdit()
        val tail = if (box.after.firstOrNull()?.isWhitespace() == true) "" else " "
        put(Swiped(spaceAfter(box.before), tail, found.first(), found.drop(1)), old = "")
    }

    /** Best first, in the capitals shift asks for. */
    private fun words(swipe: Swipe, path: Path): List<String> {
        val habits = habits
        val learned = habits?.learned
        val bonus = learned?.let { familiarity(swipe.previous, it, habits.own, habits.own.lean(swipe.before)) }
        return swipe.decoder.guesses(path.points, path.times, extras = habits?.swipeWords.orEmpty(), bonus = bonus).map { guess ->
            val word = learned?.written(guess.word) ?: guess.word
            when (swipe.shift) {
                ShiftState.OFF -> word
                ShiftState.ONCE -> if (word.any { it.isUpperCase() }) word else word.replaceFirstChar { it.uppercase() }
                ShiftState.LOCKED -> word.uppercase()
            }
        }
    }

    private fun spaceAfter(before: String) = TypingRules.textToInsert("a", before).dropLast(1)

    private fun put(new: Swiped, old: String): Boolean {
        if (!box.replaceBefore(old, new.inserted)) {
            forget()
            typing.updateSuggestions()
            return false
        }
        typing.note(new.inserted, deleting = old)
        typing.endsWithAutoSpace = new.inserted.isNotEmpty() && new.tail.isNotEmpty()
        swiped = new.copy(place = box.place)
        typing.updateSuggestions()
        if (new.word.isNotEmpty()) typing.shiftAfterCharacter()
        typing.updateCapitals()
        return true
    }

    /** Another word was meant: [word], which was on offer. The one it replaces takes its place. */
    fun swap(word: String): Boolean {
        val old = swiped?.takeIf { it.place == box.place } ?: return false
        feedback.key()
        typing.onEdit()
        put(old.copy(word = word, others = old.others.map { if (it == word) old.word else it }.filter { it.isNotEmpty() }), old.inserted)
        return true
    }

    /** Backspace right after a swipe removes the whole word. False when there is none. */
    fun takeBack(): Boolean {
        val old = swiped?.takeIf { it.word.isNotEmpty() && it.place == box.place && !box.hasSelection } ?: return false
        typing.onEdit()
        return put(old.copy(word = ""), old.inserted)
    }

    /** The word stays: on to the next. */
    fun keep() {
        if (swiped == null) return
        swiped = null
        typing.updateSuggestions()
    }

    fun forget() {
        swiped = null
    }

    /** The strip shows this swipe's words, or the others of the last one, instead of suggestions. */
    fun showsItsOwnWords(): Boolean {
        if (swipe != null) return true
        val last = swiped ?: return false
        if (last.place != box.place) {
            swiped = null
            return false
        }
        state.suggestions.value = last.others.take(SuggestionRanker.LIMIT)
        return true
    }

    private companion object {
        const val PREVIEW_EVERY = 60L
    }
}
