package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.LearnedWords
import com.bivav.micdrop.core.LearnedWordsStore
import com.bivav.micdrop.core.OwnWords
import com.bivav.micdrop.core.SpokenNames
import com.bivav.micdrop.core.SuggestionRanker
import com.bivav.micdrop.core.SwipeDecoder
import com.bivav.micdrop.core.SwipeWords
import com.bivav.micdrop.core.TypingContext
import com.bivav.micdrop.core.WordCompleter
import java.io.IOException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

/** The user's own, from the phone's personal dictionary and the names of contacts. A word without a shortcut has itself as [input]. */
class Shortcut(input: String, val text: String) {
    val input = input.lowercase()
    val isWord = text.lowercase() == this.input
}

/**
 * Finds words to suggest away from the main thread, so typing never waits for them. Everything stays on the phone.
 * [readNames]: the user's own words, from the Dictionary in the app.
 */
class WordSuggester(
    val list: SwipeWords, private val store: LearnedWordsStore, dispatcher: CoroutineDispatcher, private val readNames: () -> List<String>,
    private val readShortcuts: () -> List<Shortcut>,
) {
    /** What the user's words mean for suggestions and swipes. */
    class Habits(val learned: LearnedWords, list: SwipeWords, shortcuts: List<Shortcut>) {
        val own = OwnWords(learned, list)
        val swipeWords = learned.swipeWords + shortcuts.filter { it.isWord }.mapNotNull { SwipeDecoder.ExtraWord.of(it.text) }
    }

    // One at a time: what is read here is also changed here.
    private val turns = dispatcher.limitedParallelism(1)
    private val completer = WordCompleter(list)
    private var habits: Habits? = null
    private var names = emptyList<String>()
    private var shortcuts = emptyList<Shortcut>()

    /** Reads the learned words again, as the app may have cleared them, the user's own and the shortcuts. */
    suspend fun refresh() = withContext(turns) {
        names = SpokenNames.typed(readNames(), list)
        shortcuts = names.map { Shortcut(it, it) } + readShortcuts()
        use(store.load())
    }

    suspend fun habits(): Habits = withContext(turns) { known() }

    /** Best first. [before]: the text before the cursor. */
    suspend fun suggestions(context: TypingContext, before: String): List<String> = withContext(turns) {
        val habits = known()
        val typed = context.partial.lowercase()
        val mine = if (context.isWord && typed.isNotEmpty()) shortcuts.filter { it.input.startsWith(typed) } else emptyList()
        val hints = completer.hints(context.partial).copy(names = mine.filter { it.isWord }.map { it.text })
        val lean = habits.own.lean(before.dropLast(context.partial.length))
        val meant = mine.filter { !it.isWord && it.input == typed }.map { it.text } // omw: On my way!
        (meant + SuggestionRanker.suggestions(context, hints, habits.learned, habits.own, lean)).distinct().take(SuggestionRanker.LIMIT)
    }

    suspend fun learn(message: String, isComplete: Boolean, isDictated: Boolean = false) = withContext(turns) {
        try {
            use(store.learn(message, isComplete, isDictated))
        } catch (_: IOException) {
            // The storage is full. These words aren't learned.
        }
    }

    private fun known(): Habits = habits ?: use(store.load())

    private fun use(words: LearnedWords): Habits =
        Habits(words.inTheUsersSpelling().knowing(list).spelledAs(names), list, shortcuts).also { habits = it }
}
