package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.LearnedWords
import com.bivav.micdrop.core.LearnedWordsStore
import com.bivav.micdrop.core.OwnWords
import com.bivav.micdrop.core.SuggestionRanker
import com.bivav.micdrop.core.SwipeWords
import com.bivav.micdrop.core.TypingContext
import com.bivav.micdrop.core.WordCompleter
import java.io.IOException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

/** Finds words to suggest away from the main thread, so typing never waits for them. Everything stays on the phone. */
class WordSuggester(val list: SwipeWords, private val store: LearnedWordsStore, dispatcher: CoroutineDispatcher) {
    /** What the user's words mean for suggestions and swipes. */
    class Habits(val learned: LearnedWords, list: SwipeWords) {
        val own = OwnWords(learned, list)
        val swipeWords = learned.swipeWords
    }

    // One at a time: what is read here is also changed here.
    private val turns = dispatcher.limitedParallelism(1)
    private val completer = WordCompleter(list)
    private var habits: Habits? = null

    /** Reads the learned words again: the app may have cleared them. */
    suspend fun refresh() = withContext(turns) { use(store.load()) }

    suspend fun habits(): Habits = withContext(turns) { known() }

    /** Best first. [before]: the text before the cursor. */
    suspend fun suggestions(context: TypingContext, before: String): List<String> = withContext(turns) {
        val habits = known()
        val hints = completer.hints(context.partial)
        val lean = habits.own.lean(before.dropLast(context.partial.length))
        SuggestionRanker.suggestions(context, hints, habits.learned, habits.own, lean)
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
        Habits(words.inTheUsersSpelling().knowing(list), list).also { habits = it }
}
