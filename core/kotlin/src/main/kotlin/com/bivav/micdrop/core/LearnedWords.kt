package com.bivav.micdrop.core

import java.io.File
import kotlinx.serialization.Serializable

/**
 * Words and word pairs the user has typed or dictated, with how often. Kept on the phone only (see [LearnedWordsStore]).
 * Never changes: learning gives a new one, so it can be used on several threads.
 */
@Serializable
public class LearnedWords internal constructor(
    /** Lowercased word → entry. */
    internal val words: Map<String, Entry> = emptyMap(),
    /** "previous next", lowercased → entry ([Entry.text] is the next word). */
    internal val pairs: Map<String, Entry> = emptyMap(),
    private val messages: Int = 0,
    /** Lowercased words the user deleted: they aren't learned again. */
    private val removed: Set<String> = emptySet(),
) {
    public constructor() : this(emptyMap())

    @Serializable
    internal data class Entry(
        /** As the user mostly writes it (Asha, iPhone, thik). */
        val text: String,
        val uses: Int,
        /** How many of those were dictated: someone else's spelling, and maybe misheard. */
        val heard: Int = 0,
        /** The message it was last used in. The oldest go first when the list is full. */
        val last: Int,
        /** How often it was written without capitals, and with which ones. Not counted: a sentence's first capital. */
        val plain: Int = 0,
        val capitals: Map<String, Int> = emptyMap(),
        /** The user wrote [text] in the Dictionary: no other spelling takes its place. */
        val isCorrected: Boolean = false,
    ) {
        val typed: Int get() = uses - heard
        val capitalUses: Int get() = capitals.values.sum()

        fun used(dictated: Boolean, message: Int) = copy(uses = uses + 1, heard = heard + if (dictated) 1 else 0, last = message)

        /** Both as one. */
        fun joined(other: Entry?) =
            if (other == null) this else copy(uses = uses + other.uses, heard = heard + other.heard, last = maxOf(last, other.last))

        fun knowing(list: SwipeWords, key: String): Entry {
            if (isCorrected) return this
            val isClear = (if (text == key) plain else capitalUses) >= 2
            if (isClear && !isShouted(text)) return this
            val usual = list.written(key)
            return if (usual == null || isClear && isShouted(usual)) this else copy(text = usual)
        }
    }

    public val count: Int get() = words.size

    /**
     * Learns from a finished message, or part of one. [isComplete] is false when it may stop in the middle of a word.
     * A dictated message counts each word once, so what was misheard twice in it still isn't trusted.
     */
    public fun learning(message: String, isComplete: Boolean, isDictated: Boolean = false): LearnedWords {
        val words = HashMap(words)
        val pairs = HashMap(pairs)
        val number = messages + 1
        val seen = HashSet<String>()
        val lines = message.splitWhere { it.isNewline() }
        lines.forEachIndexed { i, line ->
            var tokens = line.tokens()
            val mayBeCut = i == lines.lastIndex && line.takeLastCharacters(1).isLetter() && message.endsWith(line)
            if (!isComplete && mayBeCut) tokens = tokens.dropLast(1)
            var previous: String? = null
            for (token in tokens) {
                val word = Words.word(token)
                if (word == null || word.characterCount > MAX_LENGTH) {
                    previous = null
                    continue
                }
                val text = Words.plain(word)
                val key = text.lowercase()
                // Dictation can also write Devanagari, which these keys can't.
                if (isDictated && key.any { it !in 'a'..'z' && it != '\'' }) {
                    previous = null
                    continue
                }
                if (key in removed) {
                    previous = null
                    continue
                }
                if (!isDictated || seen.add(key)) words[key] = noted(words[key], text, key, previous == null, isDictated, number)
                val pair = previous?.let { "$it $key" }
                if (pair != null && (!isDictated || seen.add(pair))) {
                    pairs[pair] = (pairs[pair] ?: Entry(key, uses = 0, last = 0)).used(isDictated, number)
                }
                previous = if (Words.endsSentence(token)) null else key
            }
        }
        return LearnedWords(trimmed(words, MAX_WORDS), trimmed(pairs, MAX_PAIRS), number, removed)
    }

    /** Counts how the word was written: one "Birthday" must not outweigh many a "birthday". */
    private fun noted(old: Entry?, text: String, key: String, startsSentence: Boolean, isDictated: Boolean, number: Int): Entry {
        val entry = (old ?: Entry(key, uses = 0, last = 0)).used(isDictated, number)
        if (entry.isCorrected) return entry
        // Typed capitals win over dictated ones.
        if (isDictated && old != null && old.typed > 0) return entry
        // A sentence's first word is capitalized for the sentence, not for itself.
        if (startsSentence && text != key && text.drop(1) == key.drop(1)) return entry
        val startsOver = !isDictated && old != null && old.typed == 0
        var plain = if (startsOver) 0 else entry.plain
        var capitals = if (startsOver) emptyMap() else entry.capitals
        if (text == key) plain++ else capitals = capitals + (text to (capitals[text] ?: 0) + 1)
        // As often with a capital as without: it can do without. KTM and Ktm as often: the quieter one.
        val usual = capitals.entries.maxWithOrNull(
            compareBy<Map.Entry<String, Int>> { it.value }.thenBy { if (isShouted(it.key)) 0 else 1 }.thenBy { it.key },
        )
        return entry.copy(plain = plain, capitals = capitals,
            text = if (usual != null && capitals.values.sum() > plain) usual.key else key)
    }

    /**
     * These words with the usual spelling of those in [list], unless the user clearly has their own: written that way
     * twice, and not just shouted.
     */
    public fun knowing(list: SwipeWords): LearnedWords =
        LearnedWords(words.mapValues { (key, entry) -> entry.knowing(list, key) }, pairs, messages, removed)

    /**
     * Without words only dictation writes that way: once the user types "cha", dictation's "chha" is gone. The two are
     * one swipe, and would be offered side by side.
     */
    public fun inTheUsersSpelling(): LearnedWords {
        if (words.values.none { it.heard > 0 }) return this
        // The keys a word takes, a double letter being one.
        fun path(word: String) = word.replace("'", "").let { keys -> keys.filterIndexed { i, c -> i == 0 || keys[i - 1] != c } }
        val typed = words.filterValues { it.typed >= MIN_USES_WHEN_UNKNOWN }.keys.mapTo(HashSet(), ::path)
        val others = words.filter { (key, entry) -> entry.typed == 0 && key !in CommonWords.rank && path(key) in typed }.keys
        if (others.isEmpty()) return this
        return LearnedWords(words - others, pairs.filterKeys { pair -> pair.split(" ").none { it in others } }, messages, removed)
    }

    // In the Dictionary

    /**
     * The words the keyboard only knows from the user, the most used first. Not those in [besides], which are shown on their own, and
     * not English ones: the keyboard would still know them without this.
     */
    public fun shown(list: SwipeWords, besides: List<String> = emptyList()): List<String> {
        val mine = besides.mapTo(HashSet()) { Words.plain(it).lowercase() }
        return inTheUsersSpelling().words.filter { (key, entry) ->
            entry.uses >= MIN_USES_WHEN_UNKNOWN && key !in mine && list.commonness(key) == null &&
                key !in CommonWords.rank && key !in CommonWords.contractions
        }.entries.sortedWith(compareBy<Map.Entry<String, Entry>, Entry>(mostUsedFirst) { it.value }.thenBy { it.key }).map { it.value.text }
    }

    /** Without [word], which isn't learned again. */
    public fun removing(word: String): LearnedWords {
        val key = Words.plain(word).lowercase()
        return LearnedWords(words - key, pairs.filterKeys { pair -> key !in pair.split(" ") }, messages, removed + key)
    }

    /**
     * With [word] written the way it is [typed], for good. What is known about the old spelling goes to the new one, and the old one
     * isn't learned again. Everyday words get no capitals: "Will" must not change every "will".
     */
    public fun correcting(word: String, typed: String): LearnedWords {
        val old = Words.plain(word).lowercase()
        val text = word(typed) ?: return this
        val entry = words[old] ?: return this
        val new = text.lowercase()
        val there = if (new == old) null else words[new]
        // The user wrote it, whoever was heard saying it before.
        val joined = entry.joined(there).copy(heard = 0)
        val corrected = if (new !in CommonWords.rank) joined.copy(text = text, isCorrected = true)
            else joined.copy(
                text = there?.text ?: new, plain = there?.plain ?: joined.uses, capitals = there?.capitals ?: emptyMap(), isCorrected = false,
            )
        if (new == old) return LearnedWords(words + (new to corrected), pairs, messages, removed)
        val pairs = HashMap<String, Entry>()
        for ((pair, next) in this.pairs) {
            val key = pair.split(" ").map { if (it == old) new else it }
            pairs.merge(key.joinToString(" "), next.copy(text = key.last()), Entry::joined)
        }
        return LearnedWords(words - old + (new to corrected), pairs, messages, removed + old - new)
    }

    /** The words of [names] can be learned again: the user wrote them into their own. */
    public fun allowing(names: List<String>): LearnedWords {
        val left = removed - names.flatMap { it.tokens() }.map { Words.plain(it).lowercase() }.toSet()
        return if (left.size == removed.size) this else LearnedWords(words, pairs, messages, left)
    }

    /** These words, written the way they are in [mine]. Not everyday ones: the name "Will" must not change every "will". */
    public fun spelledAs(mine: List<String>): LearnedWords {
        val own = mine.associateBy { it.lowercase() } - CommonWords.rank.keys
        return LearnedWords(words.mapValues { (key, entry) -> own[key]?.let { entry.copy(text = it) } ?: entry }, pairs, messages, removed)
    }

    // Lookup, by lowercased words

    internal fun uses(word: String): Int = words[word]?.uses ?: 0

    internal fun uses(word: String, previous: String?): Int = if (previous == null) 0 else pairs["$previous $word"]?.uses ?: 0

    internal fun text(word: String): String? = words[word]?.text

    /** How the user writes a word, if they have. */
    public fun written(word: String): String = text(word.lowercase()) ?: word

    /** Words that go on from [prefix], used often enough to trust. */
    internal fun completions(prefix: String): List<String> = words
        .filter { (key, entry) -> entry.uses >= MIN_USES_WHEN_UNKNOWN && key.length > prefix.length && key.startsWith(prefix) }
        .keys.toList()

    /** Words typed after [previous], most used first. */
    internal fun next(previous: String): List<String> = pairs.filterKeys { it.startsWith("$previous ") }.values
        .sortedWith(mostUsedFirst).map { it.text }

    /** The words used often enough to be swiped, as the user writes them. Not only English ones. */
    public val swipeWords: List<SwipeDecoder.ExtraWord>
        get() = words.values.filter { it.uses >= MIN_USES_WHEN_UNKNOWN }.mapNotNull { SwipeDecoder.ExtraWord.of(it.text) }

    public companion object {
        public const val MAX_WORDS: Int = 3000
        public const val MAX_PAIRS: Int = 6000

        /** Uses before an unknown word is suggested, so a one-off typo never is. */
        internal const val MIN_USES_WHEN_UNKNOWN: Int = 2

        private const val MAX_LENGTH = 30

        /** What is [typed] as a word that can be learned. Null when it is anything else, or more than one. */
        public fun word(typed: String): String? =
            typed.tokens().singleOrNull()?.let(Words::word)?.takeIf { it.characterCount <= MAX_LENGTH }?.let(Words::plain)

        private val mostUsedFirst = compareByDescending<Entry> { it.uses }.thenByDescending { it.last }

        private fun isShouted(word: String) = word.length > 1 && word == word.uppercase()

        /** Drops the least used (then oldest) down to 90% of [limit], so it doesn't run on every message. */
        private fun trimmed(entries: Map<String, Entry>, limit: Int): Map<String, Entry> {
            if (entries.size <= limit) return entries
            return entries.entries.sortedWith(compareBy(mostUsedFirst) { it.value }).take(limit * 9 / 10)
                .associate { it.key to it.value }
        }
    }
}

/** [LearnedWords] in a file. */
public class LearnedWordsStore(directory: File) {
    private val file = JsonFile(File(directory, "learned-words.json"), LearnedWords.serializer(), keepsDamaged = true)

    /** Empty when nothing is stored, or what was there is damaged and was set aside. */
    public fun load(): LearnedWords = file.read() ?: LearnedWords()

    /** Adds a message to what is stored now, so words cleared in the app stay cleared. */
    public fun learn(message: String, isComplete: Boolean, isDictated: Boolean = false): LearnedWords =
        change { it.learning(message, isComplete, isDictated) }

    /** Changes what is stored now. */
    public fun change(change: (LearnedWords) -> LearnedWords): LearnedWords = file.update { change(it ?: LearnedWords()) }

    /** What is stored now, after [LearnedWords.allowing] the words of [names]. Nothing is written when that changes nothing. */
    public fun allow(names: List<String>): LearnedWords {
        val words = load()
        return if (words.allowing(names) === words) words else change { it.allowing(names) }
    }

    public fun clear() {
        file.delete()
    }
}
