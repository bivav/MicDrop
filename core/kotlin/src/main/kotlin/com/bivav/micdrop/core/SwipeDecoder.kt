package com.bivav.micdrop.core

import kotlin.math.abs
import kotlin.math.ln
import kotlin.math.sqrt

/** Where the letters a…z are, in key widths from middle to middle, so the same numbers fit any keyboard size. */
public class SwipeLayout(centers: List<Point>) {
    internal val xs = FloatArray(26) { centers[it].x }
    internal val ys = FloatArray(26) { centers[it].y }

    init {
        require(centers.size == 26)
    }

    public companion object {
        /** QWERTY with the usual offsets. [rowHeight] is in key widths. */
        public fun qwerty(rowHeight: Float): SwipeLayout {
            val centers = Array(26) { Point(0f, 0f) }
            listOf("qwertyuiop" to 0.5f, "asdfghjkl" to 1f, "zxcvbnm" to 2f).forEachIndexed { row, (letters, inset) ->
                letters.forEachIndexed { column, c -> centers[c - 'a'] = Point(inset + column, (row + 0.5f) * rowHeight) }
            }
            return SwipeLayout(centers.asList())
        }
    }
}

/**
 * Turns the path of a finger into words: compares it with the ideal path through each word's letters, then weighs how
 * common the word is. (The idea of SHARK², Kristensson & Zhai 2004, with an elastic match between the paths.)
 *
 * The same as the Swift core's, number for number. The numbers were tuned with `tools/swipe/eval` on recorded swipes:
 * change them in both, and run `tools/swipe/compare`.
 */
public class SwipeDecoder(private val words: SwipeWords, private val layout: SwipeLayout) {
    /** A word that isn't in the list: one the user taught the keyboard. */
    public class ExtraWord private constructor(public val text: String, internal val letters: IntArray, internal val commonness: Float) {
        public companion object {
            /** Null when there is nothing to swipe: fewer than two different letters, or letters QWERTY doesn't have. */
            public fun of(text: String, commonness: Float = 100f): ExtraWord? {
                if (text.length > MAX_LETTERS || text.any { it !in 'a'..'z' && it !in 'A'..'Z' && it != '\'' }) return null
                val letters = lettersOf(text)
                return if (letters.size > 1) ExtraWord(text, letters, commonness) else null
            }
        }
    }

    /** Lower [cost] is better. */
    public data class Guess(val word: String, val cost: Float)

    private class End(val letter: Int, val cost: Float)

    /**
     * Best first. [path] is in key widths, in the layout's coordinates; [times] says when the finger was at each point,
     * in seconds. [bonus]: what else speaks for a word (the words before it, the user's habits); it lowers the cost.
     */
    public fun guesses(
        path: List<Point>,
        times: List<Double> = emptyList(),
        limit: Int = 4,
        extras: List<ExtraWord> = emptyList(),
        bonus: ((String) -> Float)? = null,
    ): List<Guess> {
        if (path.isEmpty()) return emptyList()
        val swipe = Path.of(path)
        val pace = Pace.of(layout, swipe, times)
        // With a bonus, the best few by path are kept and then weighed again. An extra word may be in the list too.
        val search = Search(layout, swipe, if (bonus == null && extras.isEmpty() && pace == null) limit else maxOf(limit, 24))
        val starts = nearest(path.first())
        val ends = nearest(path.last())
        val letters = IntArray(MAX_LETTERS)

        for (start in starts) {
            for (end in ends) {
                val edges = START * start.cost + END * end.cost
                for (word in words.group(start.letter, end.letter)) {
                    val known = edges + COMMONNESS * (255 - words.commonness(word))
                    // Most common first, so nothing after this one in the group can do better either.
                    if (known >= search.worst) break
                    var count = 0
                    words.forEachByte(word) { count = addLetter(it, letters, count) }
                    search.consider(word, letters, count, known)
                }
            }
        }
        extras.forEachIndexed { i, extra ->
            val start = starts.find { it.letter == extra.letters.first() }
            val end = ends.find { it.letter == extra.letters.last() }
            if (start != null && end != null) {
                val known = START * start.cost + END * end.cost + COMMONNESS * (255 - extra.commonness)
                search.consider(words.count + i, extra.letters, extra.letters.size, known)
            }
        }
        val guesses = search.best.map { found ->
            val text = if (found.word < words.count) words.text(found.word) else extras[found.word - words.count].text
            Guess(text, found.cost + (pace?.cost(text) ?: 0f) - (bonus?.invoke(text) ?: 0f))
        }.sortedBy { it.cost }.toMutableList()
        if (pace != null && guesses.isNotEmpty() && !pace.holds(guesses[0].word)) {
            val first = guesses[0]
            val held = guesses.indexOfFirst {
                it.cost < first.cost + HOLD && pace.holds(it.word) && lettersOf(it.word).contentEquals(lettersOf(first.word)) &&
                    !isMuchRarer(it.word, first.word)
            }
            if (held >= 0) guesses.add(0, guesses.removeAt(held))
        }
        return guesses.distinctBy { it.word.lowercase() }.take(limit)
    }

    /** Never for the user's own words, which the list lacks. */
    private fun isMuchRarer(word: String, other: String): Boolean {
        val commonness = words.commonness(word.lowercase()) ?: return false
        val others = words.commonness(other.lowercase()) ?: return false
        return commonness < others - HOLD_RARER
    }

    private fun nearest(point: Point): List<End> = (0 until 26)
        .map { End(it, maxOf(0f, length(layout.xs[it] - point.x, layout.ys[it] - point.y) - SLACK)) }
        .sortedBy { it.cost }.take(END_KEYS)

    private class Path(val xs: FloatArray, val ys: FloatArray) {
        val size get() = xs.size

        val length: Float = (1 until xs.size).fold(0f) { sum, i -> sum + length(xs[i] - xs[i - 1], ys[i] - ys[i - 1]) }

        /** [POINTS] points at equal steps along the path, however fast the finger went. */
        fun resampled(): Path {
            val outX = FloatArray(POINTS) { xs[size - 1] }
            val outY = FloatArray(POINTS) { ys[size - 1] }
            outX[0] = xs[0]
            outY[0] = ys[0]
            val step = length / (POINTS - 1)
            if (!(step > 0)) return Path(FloatArray(POINTS) { xs[0] }, FloatArray(POINTS) { ys[0] })
            var made = 1
            var walked = 0f
            for (i in 1 until size) {
                val dx = xs[i] - xs[i - 1]
                val dy = ys[i] - ys[i - 1]
                val piece = length(dx, dy)
                if (!(piece > 0)) continue
                while (made < POINTS - 1 && made * step <= walked + piece) {
                    val t = (made * step - walked) / piece
                    outX[made] = xs[i - 1] + dx * t
                    outY[made] = ys[i - 1] + dy * t
                    made++
                }
                walked += piece
            }
            return Path(outX, outY)
        }

        companion object {
            fun of(points: List<Point>) = Path(FloatArray(points.size) { points[it].x }, FloatArray(points.size) { points[it].y })
        }
    }

    /** Where the finger spent its time. */
    private class Pace private constructor(private val near: IntArray, private val seconds: FloatArray, private val total: Float) {
        /** A bit for each letter. A double one counts once. */
        private class Letters(val all: Int, val doubled: Int, val count: Int, val endsDoubled: Boolean)

        /** Whether the finger clearly stopped on this word's double letter. */
        fun holds(word: String): Boolean {
            val (there, elsewhere) = lingering(lettersIn(word))
            return there > HOLD_TIME && there > HOLD_RATIO * elsewhere
        }

        fun cost(word: String): Float {
            val letters = lettersIn(word)
            var cost = AWAY * (1 - timeNear(letters.all) / total)
            if (letters.doubled != 0) {
                val (there, elsewhere) = lingering(letters)
                val ratio = maxOf(there, 0.001f) / maxOf(elsewhere, 0.001f)
                cost -= DOUBLE * (if (letters.endsDoubled) DOUBLE_AT_END else 1f) * ln(ratio).coerceIn(0f, 1.5f)
            }
            return cost
        }

        private fun timeNear(letters: Int): Float {
            var time = 0f
            for (i in near.indices) if (near[i] and letters != 0) time += seconds[i]
            return time
        }

        /** Seconds on the average double letter, and on the average other one. */
        private fun lingering(letters: Letters): Pair<Float, Float> {
            val doubles = Integer.bitCount(letters.doubled)
            if (doubles == 0) return 0f to 0f
            val time = timeNear(letters.doubled)
            return time / doubles to (total - time) / maxOf(1, letters.count - doubles)
        }

        private fun lettersIn(word: String): Letters {
            var all = 0
            var doubled = 0
            var last = 0
            var count = 0
            var endsDoubled = false
            for (c in word) {
                val letter = letterOf(c.code)
                if (letter < 0) continue
                val bit = 1 shl letter
                endsDoubled = bit == last
                if (endsDoubled) doubled = doubled or bit else count++
                all = all or bit
                last = bit
            }
            return Letters(all, doubled, count, endsDoubled)
        }

        companion object {
            fun of(layout: SwipeLayout, path: Path, times: List<Double>): Pace? {
                if (times.size != path.size || path.size < 2) return null
                val near = IntArray(path.size - 1)
                val seconds = FloatArray(path.size - 1)
                var pieces = 0
                var total = 0f
                for (i in 1 until path.size) {
                    val time = maxOf(0.0, times[i] - times[i - 1]).toFloat()
                    val x = (path.xs[i] + path.xs[i - 1]) / 2
                    val y = (path.ys[i] + path.ys[i - 1]) / 2
                    var letters = 0
                    for (l in 0 until 26) if (length(layout.xs[l] - x, layout.ys[l] - y) < 0.7f) letters = letters or (1 shl l)
                    if (pieces == 0 || near[pieces - 1] != letters) near[pieces++] = letters
                    seconds[pieces - 1] += time
                    total += time
                }
                return if (total > 0) Pace(near.copyOf(pieces), seconds.copyOf(pieces), total) else null
            }
        }
    }

    private class Found(val word: Int, val cost: Float)

    /** One swipe against many words, keeping the best [kept]. */
    private class Search(private val layout: SwipeLayout, path: Path, private val kept: Int) {
        private val swipe = path.resampled()
        private val swipeLength = path.length

        /** How far each letter is from the nearest part of the path. */
        private val misses = FloatArray(26) { distance(layout.xs[it], layout.ys[it], swipe) }
        private val idealX = FloatArray(POINTS)
        private val idealY = FloatArray(POINTS)
        private var before = FloatArray(POINTS + 2)
        private var now = FloatArray(POINTS + 2)

        val best = ArrayList<Found>()

        /** A word must cost less than this to be kept. */
        var worst = Float.POSITIVE_INFINITY
            private set

        fun consider(word: Int, letters: IntArray, count: Int, known: Float) {
            if (count <= 1 || known >= worst) return
            var missed = 0f
            var idealLength = 0f
            var farthest = 0f
            for (i in 0 until count) {
                val miss = misses[letters[i]]
                farthest = maxOf(farthest, miss)
                missed += maxOf(0f, miss - SLACK)
                if (i > 0) idealLength += leg(letters, i)
            }
            if (farthest >= FARTHEST_MISS || idealLength >= swipeLength * 1.8f + 1.5f || swipeLength >= idealLength * 1.8f + 2.5f) return
            val cheap = known + MISS * missed + LENGTH * abs(ln((swipeLength + 1) / (idealLength + 1)))
            if (cheap >= worst) return

            drawIdeal(letters, count, idealLength)
            val warped = warp((worst - cheap) / PATH * POINTS)
            val cost = cheap + PATH * warped / POINTS
            if (!(cost < worst)) return
            val at = best.indexOfFirst { cost < it.cost }
            best.add(if (at >= 0) at else best.size, Found(word, cost))
            if (best.size > kept) best.removeAt(best.size - 1)
            if (best.size == kept) worst = best[kept - 1].cost
        }

        private fun leg(letters: IntArray, i: Int) =
            length(layout.xs[letters[i]] - layout.xs[letters[i - 1]], layout.ys[letters[i]] - layout.ys[letters[i - 1]])

        /** Straight lines from letter to letter, as [POINTS] points at equal steps. */
        private fun drawIdeal(letters: IntArray, count: Int, length: Float) {
            val step = length / (POINTS - 1)
            var made = 0
            var walked = 0f
            for (i in 1 until count) {
                val fromX = layout.xs[letters[i - 1]]
                val fromY = layout.ys[letters[i - 1]]
                val dx = layout.xs[letters[i]] - fromX
                val dy = layout.ys[letters[i]] - fromY
                val piece = length(dx, dy)
                while (made < POINTS - 1 && made * step <= walked + piece) {
                    val t = (made * step - walked) / piece
                    idealX[made] = fromX + dx * t
                    idealY[made] = fromY + dy * t
                    made++
                }
                walked += piece
            }
            while (made < POINTS) {
                idealX[made] = layout.xs[letters[count - 1]]
                idealY[made] = layout.ys[letters[count - 1]]
                made++
            }
        }

        /**
         * The least total distance between the two paths when either may lag a little (dynamic time warping). Infinite
         * once it passes [limit].
         */
        private fun warp(limit: Float): Float {
            before.fill(Float.POSITIVE_INFINITY)
            now.fill(Float.POSITIVE_INFINITY)
            before[0] = 0f // each row has a border cell at either side
            for (i in 0 until POINTS) {
                val low = maxOf(0, i - BAND)
                val high = minOf(POINTS - 1, i + BAND)
                now[low] = Float.POSITIVE_INFINITY
                var least = Float.POSITIVE_INFINITY
                for (j in low..high) {
                    val reached = minOf(before[j], before[j + 1], now[j])
                    val cost = reached + maxOf(0f, length(swipe.xs[i] - idealX[j], swipe.ys[i] - idealY[j]) - SLACK)
                    now[j + 1] = cost
                    least = minOf(least, cost)
                }
                now[high + 2] = Float.POSITIVE_INFINITY
                if (least > limit) return Float.POSITIVE_INFINITY
                val row = before
                before = now
                now = row
            }
            return before[POINTS]
        }
    }

    internal companion object {
        const val POINTS = 32
        const val MAX_LETTERS = 40

        /** Letters nearest the start (and the end) that a word may start (end) with. */
        const val END_KEYS = 8

        /** Distance from the ideal path that costs nothing: nobody hits the middle of every key. */
        const val SLACK = 0.3f

        /** Weight of the path against how common the word is. */
        const val PATH = 15f

        /** Weight of a letter the path never came near. */
        const val MISS = 0.67f

        /** A letter this far from the whole path rules a word out. */
        const val FARTHEST_MISS = 1.5f

        /** Extra weight of the first and last letter. */
        const val START = 3.4f
        const val END = 1.5f

        /** Weight of being longer or shorter than the ideal path. */
        const val LENGTH = 1.5f
        const val COMMONNESS = 0.05f

        /** How far the two paths may run out of step, in points. */
        const val BAND = 3

        /** Weight of the time spent away from a word's letters: fingers slow down at the letters they mean. */
        const val AWAY = 2f

        /** What lingering on a double letter earns at most. Not lingering costs nothing: most people don't. */
        const val DOUBLE = 2.5f

        /** How much of that counts when the double letter ends the word: people rest there before they lift. */
        const val DOUBLE_AT_END = 0.75f

        /**
         * A clear hold asks for the double letter: "too", not "to". It lasts that many seconds, and that many times the
         * time spent on the average other letter (slow swipers linger everywhere).
         */
        const val HOLD_TIME = 0.4f
        const val HOLD_RATIO = 1.5f

        /** The most a held word may cost over the one on the same path it replaces, and how much rarer it may be. */
        const val HOLD = 3f
        const val HOLD_RARER = 60f

        fun length(x: Float, y: Float): Float = sqrt(x * x + y * y)

        /** 0…25, or -1 for anything but a plain letter. */
        fun letterOf(byte: Int): Int = ((byte or 0x20) - 97).let { if (it in 0..25) it else -1 }

        /** Adds a letter to the keys a word goes through: no apostrophes, and a double letter once. Returns how many. */
        fun addLetter(byte: Int, letters: IntArray, count: Int): Int {
            val letter = letterOf(byte)
            if (letter < 0 || count > 0 && letters[count - 1] == letter || count == letters.size) return count
            letters[count] = letter
            return count + 1
        }

        fun lettersOf(word: String): IntArray {
            val letters = IntArray(MAX_LETTERS)
            var count = 0
            for (byte in word.encodeToByteArray()) count = addLetter(byte.toInt(), letters, count)
            return letters.copyOf(count)
        }

        /** From a point to the nearest piece of a path. */
        private fun distance(x: Float, y: Float, path: Path): Float {
            var best = Float.POSITIVE_INFINITY
            for (i in 1 until path.size) {
                val abX = path.xs[i] - path.xs[i - 1]
                val abY = path.ys[i] - path.ys[i - 1]
                val square = abX * abX + abY * abY
                val t = if (square > 0) (((x - path.xs[i - 1]) * abX + (y - path.ys[i - 1]) * abY) / square).coerceIn(0f, 1f) else 0f
                val dx = path.xs[i - 1] + abX * t - x
                val dy = path.ys[i - 1] + abY * t - y
                best = minOf(best, dx * dx + dy * dy)
            }
            return sqrt(best)
        }
    }
}

/**
 * What speaks for a swiped word besides its path: what usually follows [previous] (lowercased), and what the user types.
 * Only enough to decide between close words, however much they have typed: more made guesses worse.
 * [lean]: which language the text before is in, from [OwnWords.lean].
 */
public fun familiarity(previous: String?, learned: LearnedWords, own: OwnWords? = null, lean: Float = 0f): (String) -> Float {
    val following = previous?.let { CommonWords.following[it] }.orEmpty()
    val usesOfPrevious = (previous?.let { learned.uses(it) } ?: 0).toFloat()
    return { guess ->
        val word = guess.lowercase()
        var score = minOf(0.8f, 0.2f * log2(1f + learned.uses(word)))
        // How often this word is what came next, not just how often it did.
        score += 4.8f * sqrt(learned.uses(word, previous) / (usesOfPrevious + 5))
        val place = following.indexOf(word)
        if (place >= 0) score += 1.2f - 0.1f * place
        if (lean != 0f && own?.contains(word) == true) score += 3 * lean
        score
    }
}

private fun log2(x: Float): Float = kotlin.math.log2(x)
