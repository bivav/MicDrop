package com.bivav.micdrop.core

import java.io.File
import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.double
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrl

internal val shared = File(System.getProperty("shared"))
internal val wordList: SwipeWords by lazy { SwipeWords.read(ByteBuffer.wrap(File(shared, "data/swipe-words.bin").readBytes()))!! }

/** Runs `shared/examples`, which the Swift core runs too: the same input must give the same result in both. */
class SharedExamplesTest {
    @Test fun everyFileIsRun() {
        val files = File(shared, "examples").list()!!.filter { it.endsWith(".json") }.toSet()
        assertEquals(setOf("typing", "language", "touch", "words", "swipe", "emoji", "openai", "clipboard", "orders").map { "$it.json" }.toSet(), files)
    }

    @Test fun typing() = run("typing")
    @Test fun language() = run("language")
    @Test fun touch() = run("touch")
    @Test fun words() = run("words")
    @Test fun swipe() = run("swipe")
    @Test fun emoji() = run("emoji")
    @Test fun openai() = run("openai")
    @Test fun clipboard() = run("clipboard")
    @Test fun orders() = run("orders")

    private fun run(file: String) {
        val cases = Json.parseToJsonElement(File(shared, "examples/$file.json").readText()).jsonObject["cases"]!!.jsonArray
        assertTrue(cases.isNotEmpty())
        val wrong = cases.mapNotNull {
            val call = it.jsonObject["call"]!!.jsonPrimitive.content
            val input = it.jsonObject["in"]!!.jsonObject
            val expected = it.jsonObject["out"]!!
            val out = json(typing(call, Input(input)) ?: words(call, Input(input)) ?: orders(call, Input(input)) ?: others(call, Input(input)))
            if (same(expected, out)) null else "$call ${input.toString().take(300)}\n  expected $expected\n  got      $out"
        }
        if (wrong.isNotEmpty()) fail("${wrong.size} of ${cases.size} differ:\n" + wrong.joinToString("\n"))
    }

    private object None

    private class Input(val values: JsonObject) {
        fun optionalText(name: String) = (values[name] as? JsonPrimitive)?.contentOrNull
        fun text(name: String) = optionalText(name).orEmpty()
        fun optionalNumber(name: String) = (values[name] as? JsonPrimitive)?.doubleOrNull
        fun number(name: String) = optionalNumber(name) ?: 0.0
        fun bool(name: String) = (values[name] as? JsonPrimitive)?.booleanOrNull ?: false
        fun list(name: String) = values[name] as? JsonArray ?: JsonArray(emptyList())
        fun texts(name: String) = list(name).map { it.jsonPrimitive.content }
        val shift get() = ShiftState.valueOf(text("state").uppercase())
        val style get() = WritingStyle.valueOf(text("style").uppercase())
        val rewrite get() = Rewrite.valueOf(text("rewrite").uppercase())
        val script get() = optionalText("script")?.let { scripts.getValue(it) }
    }

    private fun name(state: ShiftState) = state.name.lowercase()

    private fun typing(call: String, i: Input): Any? = when (call) {
        "characters" -> i.text("text").characters()
        "textToInsert" -> TypingRules.textToInsert(i.text("dictated"), i.optionalText("before"))
        "autoCapitalize" -> TypingRules.shouldAutoCapitalize(i.optionalText("before"))
        "doubleSpace" -> TypingRules.doubleSpaceReplacement(i.optionalText("before"))
        "canReplace" -> TypingRules.canReplace(i.optionalText("before"), i.text("inserted"), i.optionalText("selected"))
        "replacementText" -> TypingRules.replacementText(i.text("text"), i.text("inserted"), i.optionalText("before"))
        "shiftTapped" -> name(TypingRules.nextShift(i.shift, i.bool("double")))
        "shiftBeforeCharacter" -> name(TypingRules.shiftBeforeCharacter(i.shift, i.bool("held")))
        "shiftAfterCharacter" -> name(TypingRules.shiftAfterCharacter(i.shift, i.bool("held")))
        "shiftReleased" -> name(TypingRules.shiftAfterHoldRelease(i.shift, i.bool("typed"), i.bool("pressed")))
        "typedRun" -> {
            val run = TypedRun()
            for (step in i.list("steps").map { Input(it.jsonObject) }) {
                val deletes = step.optionalNumber("delete")?.toInt()
                if (deletes != null) repeat(deletes) { run.deleteBackward(lengthToDelete(run.text)) }
                else repeat(step.optionalNumber("times")?.toInt() ?: 1) { run.insert(step.text("insert"), step.optionalText("after")) }
            }
            mapOf("length" to run.text.characterCount, "start" to run.text.takeCharacters(20), "wholeWords" to run.wholeWords.takeCharacters(20),
                "core" to run.core.takeCharacters(20), "replacement" to run.replacement(" FIXED ").takeCharacters(20))
        }
        "typingContext" -> TypingContext(i.optionalText("before"), i.optionalText("after"))
            .let { mapOf("partial" to it.partial, "previous" to it.previous, "isWord" to it.isWord) }
        "visiblePart" -> MessageToFix.visiblePart(i.text("before"))
        "fixEdit" -> MessageToFix.edit(i.text("from"), i.text("to")).inserted
        "isWorthFixing" -> MessageToFix.isWorthFixing(i.text("text"))
        "isPlausibleFix" -> ProofreadPrompt.isPlausible(i.text("original"), i.text("fixed"))
        "normalizedKey" -> ApiKeyFormat.normalized(i.text("key")) ?: None
        "maskedKey" -> ApiKeyFormat.masked(i.text("key"))
        "languageCommand" -> LanguageCommand.parse(i.text("transcript"))
            .let { mapOf("text" to it.text, "script" to it.script?.let { said -> scripts.entries.first { it.value == said }.key }, "asSaid" to it.asSaid) }
        "prompt" -> short(AppSettings(i.style, i.text("custom")).prompt(i.script))
        "nextStyle" -> i.style.next(withRaw = !i.bool("isListening")).name.lowercase()
        "rawText" -> RawText.write(i.text("text"), i.bool("isGrowing"))
        "spelled" -> LanguageCommand.Parsed(i.text("text"), i.script).let { mapOf("needs" to it.needsSpelling, "written" to it.asSaid(i.text("answer"))) }
        "englishLetters" -> EnglishLetters.spellOut(i.text("text"))
        "rewritePrompt" -> short(i.rewrite.prompt(i.bool("isSpoken"), i.script))
        "rewriteVerdict" -> when (i.rewrite.verdict(i.text("original"), i.text("answer"), i.bool("isSpoken"))) {
            Rewrite.Verdict.GOOD -> "good"
            Rewrite.Verdict.NO_FURTHER -> "noFurther"
            Rewrite.Verdict.REFUSED -> "refused"
        }
        "messageWithRaw" -> TypingRules.message(i.text("message"), i.text("inserted"), i.text("raw"), i.text("before"), i.text("after"))
        "undo" -> undo(i)
        else -> null
    }

    private fun short(prompt: String) =
        mapOf("length" to prompt.codePointCount(0, prompt.length), "end" to prompt.takeLastCharacters(160))

    /** Keys, dictations and rewrites in a box, and then Undo and Redo: the text after each of those, or "nothing" when it can't. */
    private fun undo(i: Input): List<String> {
        val history = EditHistory()
        var before = i.text("before")
        var after = ""
        val log = ArrayList<String>()
        fun change(inserted: String, removed: String, kind: EditHistory.Kind) {
            before = before.dropLast(removed.length)
            history.add(removed, inserted, before, after, kind)
            before += inserted
        }
        for (step in i.list("steps").map { Input(it.jsonObject) }) {
            for (key in step.text("type").characters()) change(key, "", EditHistory.Kind.Typing)
            repeat(step.number("delete").toInt()) { change("", before.takeLast(lengthToDelete(before)), EditHistory.Kind.Deleting) }
            step.optionalText("insert")?.let { text ->
                change(text, step.text("for"), step.optionalText("whole")?.let(EditHistory.Kind::Whole) ?: EditHistory.Kind.Typing)
            }
            step.optionalText("before")?.let {
                before = it
                after = step.text("after")
            }
            repeat(step.number("undo").toInt()) {
                val last = history.undoable(before, after)
                if (last != null) {
                    before = before.dropLast(last.inserted.length) + last.removed
                    history.undo()
                }
                log += if (last == null) "nothing" else before
            }
            repeat(step.number("redo").toInt()) {
                val next = history.redoable(before, after)
                if (next != null) {
                    before = before.dropLast(next.removed.length) + next.inserted
                    history.redo()
                }
                log += if (next == null) "nothing" else before
            }
        }
        return log
    }

    private fun name(key: Key) = when (key) {
        is Key.Character -> key.text
        is Key.Page -> "page ${key.label}"
        Key.Return -> "returnKey"
        else -> key.toString().lowercase()
    }

    private fun others(call: String, i: Input): Any? {
        val rows = Layouts.rows(i.number("page").toInt())
        fun frames() = Layouts.frames(rows, i.number("page").toInt(), i.number("width").toFloat(), i.number("height").toFloat(), 4f, 10f)
        return when (call) {
            "keyFrames" -> rows.flatten().zip(frames()).map { (key, r) -> listOf(name(key), r.left, r.top, r.width, r.height) }
            "keyAt" -> {
                val keys = rows.flatten()
                val at = KeyTargeting.index(Point(i.number("x").toFloat(), i.number("y").toFloat()), frames(),
                    keys.map { (it as? Key.Character)?.text }, i.optionalText("previous"))
                name(keys[at!!])
            }
            "letterProbability" -> LetterModel.logProbability(i.text("next"), i.optionalText("previous"))
            "rollover" -> rollover(i.texts("steps"))
            "isSwipe" -> {
                val detector = SwipeDetector(Point(0f, 0f), 10.0, i.optionalNumber("sinceLetter")?.let { 10 - it })
                val speed = i.number("speed")
                for (step in 0..(i.number("distance") / speed * 120).toInt()) {
                    val time = step / 120.0
                    detector.move(Point((time * speed).toFloat(), 0f), 10 + i.number("rest") + time)
                }
                detector.isSwipe
            }
            "emojiSearch" -> search.results(i.text("query"), i.texts("recents")).take(12)
            "emojiTones" -> EmojiTone.entries.map { it.apply(i.text("emoji")) }
            "emojiHasTones" -> EmojiTone.isSupported(i.text("emoji"))
            "emojiHistory" -> i.texts("steps").fold(EmojiHistory()) { history, step ->
                val parts = step.split(" ")
                if (parts[0] == "tone") history.withTone(parts[2].toIntOrNull()?.let(EmojiTone.entries::get), parts[1])
                else history.using(history.preferred(parts[1]))
            }.recents
            "transcriptionTimeout" -> OpenAIClient.transcriptionTimeout(i.number("bytes").toLong())
            "chatTimeout" -> OpenAIClient.chatTimeout(i.number("length").toInt())
            "refusal" -> refusal(OpenAIClient.refusal(i.number("status").toInt(), i.text("body")))
            "chatRequest" -> Json.parseToJsonElement(OpenAIClient.chatBody("m", i.text("system"), i.text("user"), i.number("length").toInt()))
            "chatReply" -> OpenAIClient.reply(i.text("body")) ?: None
            "liveAddress" -> LiveSession.address(i.text("server").toHttpUrl())
            "liveSettings" -> LiveSession.settings(i.texts("words"))
            "liveSound" -> LiveSession.sound(i.text("sound").encodeToByteArray())
            "liveEnd" -> LiveSession.end
            "liveEvent" -> when (val event = LiveSession.event(i.text("message"))) {
                is LiveSession.Event.More -> mapOf("more" to event.text)
                is LiveSession.Event.Whole -> mapOf("whole" to event.text)
                LiveSession.Event.Problem -> "problem"
                LiveSession.Event.Other -> "other"
            }
            "clips", "clipNames" -> clips(call, i.list("steps").map { Input(it.jsonObject) })
            else -> fail("unknown call $call")
        }
    }

    private fun clips(call: String, steps: List<Input>): Any {
        val start = 1_800_000_000_000
        var list = ClipList()
        var now = start
        fun id(text: String) = list.clips.find { it.text == text }?.id.orEmpty()
        for (step in steps) {
            now = maxOf(now + 1000, start + step.number("day").toLong() * 86_400_000)
            step.optionalText("copy")?.let { list = list.adding(it, now) }
            for (n in 1..step.number("copyMany").toInt()) {
                now += 1000
                list = list.adding("copy $n", now)
            }
            step.optionalNumber("copyLength")?.let { list = list.adding("a".repeat(it.toInt()), now) }
            step.optionalText("favourite")?.let { list = list.withFavourite(id(it), true, now) }
            step.optionalText("unfavourite")?.let { list = list.withFavourite(id(it), false, now) }
            step.optionalText("edit")?.let { list = list.editing(id(it), step.text("to")) }
            step.optionalText("delete")?.let { list = list.without(id(it)) }
            step.optionalText("name")?.let { list = list.withName(id(it), step.text("as"), now) }
            step.optionalText("save")?.let { list = list.saving(it, step.text("as"), now) }
            if (step.bool("clear")) list = list.cleared()
        }
        if (call == "clipNames") return (list.favourites + list.recent).map { listOf(it.text, it.name, it.isFavourite) }
        fun short(clips: List<Clip>) = clips.map { if (it.text.length > 40) "${it.text.length} long" else it.text }
        val recent = short(list.recent)
        return mapOf("favourites" to short(list.favourites), "count" to recent.size, "recent" to recent.take(4), "last" to recent.lastOrNull())
    }

    private fun orders(call: String, i: Input): Any? = when (call) {
        "order" -> Trigger.command(i.text("heard")) ?: None
        "orderBeginning" -> Trigger.beginning(i.text("heard"), isWhole = i.bool("whole")).name.lowercase()
        "knownOrder" -> SpokenOrder.known(i.text("heard"))?.name?.lowercase() ?: None
        "orderResult" -> SpokenOrder.result(i.text("reply"))?.let { listOf(it.place.word, it.text) } ?: None
        "orderQuestion" -> SpokenOrder.user(i.text("heard"), i.text("text"))
        "orderPrompt" -> short(SpokenOrder.system(WritingLanguage.entries.find { it.name.replace("_", "").equals(i.optionalText("language"), ignoreCase = true) }, i.texts("names"), i.texts("saved")))
        "savedKind" -> SavedKind.of(i.text("text"))?.name?.lowercase() ?: None
        "savedOrder" -> found(SpokenOrder.saved(i.text("heard"), saved(i)))
        "savedMeant" -> found(SpokenOrder.savedCalled(i.text("answer"), i.text("heard"), saved(i)))
        "savedName" -> SpokenOrder.savedName(i.text("heard")) ?: None
        "savedLabels" -> SavedText.labels(saved(i))
        else -> null
    }

    private fun found(found: SpokenOrder.Found?): Any = when (found) {
        is SpokenOrder.Found.One -> found.clip.text
        is SpokenOrder.Found.Several -> mapOf("asks" to (found.name ?: None))
        null -> None
    }

    private fun saved(i: Input): List<SavedText> {
        var list = ClipList()
        i.list("saved").map { Input(it.jsonObject) }.forEachIndexed { place, clip -> list = list.saving(clip.text("text"), clip.text("name"), now = 1_800_000_000_000 + place) }
        return list.favourites.map(::SavedText)
    }

    private fun refusal(error: DictationError) = when (error) {
        DictationError.InvalidKey -> "invalidAPIKey"
        DictationError.NoCredit -> "noCredit"
        DictationError.SpendLimit -> "spendLimit"
        DictationError.Busy -> "busy"
        DictationError.NotAllowed -> "notAllowed"
        DictationError.UnsupportedPlace -> "unsupportedPlace"
        is DictationError.Server -> "server(${error.status})"
        else -> fail("not a refusal: $error")
    }

    private fun rollover(steps: List<String>): List<String> {
        val rollover = TouchRollover<String>()
        val log = ArrayList<String>()
        fun describe(release: TouchRollover.Release<String>) = when (release) {
            is TouchRollover.Release.Commit -> "commit ${release.key}"
            is TouchRollover.Release.EndHold -> "end ${release.key}"
            TouchRollover.Release.None -> "nothing"
        }
        for (step in steps) {
            val parts = step.split(" ")
            val finger = parts.getOrNull(1)?.toIntOrNull() ?: 0
            when (parts[0]) {
                "press" -> log += rollover.begin(finger, parts[2], TouchRollover.Mode.COMMIT_ON_RELEASE).map { "commit $it" }
                "hold" -> log += rollover.begin(finger, parts[2], TouchRollover.Mode.HOLD).map { "commit $it" }
                "move" -> log += "moved ${rollover.move(finger, parts[2])}"
                "lift" -> log += describe(rollover.end(finger))
                "cancel" -> log += describe(rollover.cancel(finger))
                "flush" -> log += rollover.flush().map { "commit $it" }
                "endHolds" -> log += rollover.endHolds { it == parts[1] }.map { "end $it" }
                "cancelAll" -> log += rollover.cancelAll().map { "end $it" }
                else -> fail(step)
            }
            log += "pressed ${rollover.pressedKeys.joinToString(",")} pending ${rollover.pendingKey ?: "-"}"
        }
        return log
    }

    private fun learned(i: Input) = i.list("learned").fold(LearnedWords()) { learned, message ->
        val m = if (message is JsonObject) Input(message) else Input(JsonObject(mapOf("text" to message)))
        // What the Dictionary does
        m.optionalText("remove")?.let { return@fold learned.removing(it) }
        m.optionalText("correct")?.let { return@fold learned.correcting(it, m.text("to")) }
        if ("allow" in m.values) return@fold learned.allowing(m.texts("allow"))
        (1..(m.optionalNumber("times")?.toInt() ?: 1)).fold(learned) { now, _ ->
            now.learning(m.text("text"), isComplete = !m.bool("unfinished"), isDictated = m.bool("dictated"))
        }
    }

    private fun words(call: String, i: Input): Any? = when (call) {
        "typoDistance" -> TypoDistance.between(i.text("typed"), i.text("meant"), i.optionalNumber("limit") ?: 3.0)
            .let { if (it.isFinite()) it else None }
        "learnedWords" -> {
            var words = learned(i)
            if (i.bool("ownSpelling")) words = words.inTheUsersSpelling()
            if (i.bool("knowingList")) words = words.knowing(wordList)
            words = words.spelledAs(i.texts("mine"))
            mapOf("words" to words.words.mapValues { listOf(it.value.text, it.value.uses, it.value.typed) },
                "pairs" to words.pairs.mapValues { it.value.uses }, "swipeWords" to words.swipeWords.map { it.text }.sorted())
        }
        "learnedList" -> learned(i).shown(wordList, besides = i.texts("mine"))
        "typedWords" -> SpokenNames.typed(i.texts("mine"), wordList)
        "changedNames" -> SpokenNames.changing(i.text("old"), i.text("typed"), i.texts("mine"))
        "lean" -> OwnWords(learned(i), wordList).lean(i.text("before"))
        "suggestions" -> {
            val words = learned(i)
            val own = OwnWords(words, wordList)
            val hints = SpellingHints(!i.bool("unknown"), i.texts("corrections"), i.texts("completions"), i.texts("names"))
            SuggestionRanker.suggestions(TypingContext(i.text("before"), i.optionalText("after")), hints, words, own, own.lean(i.text("before")))
        }
        "swipe" -> {
            val before = i.optionalText("before")
            val words = if (before == null) LearnedWords() else learned(i).inTheUsersSpelling().knowing(wordList)
            val own = OwnWords(words, wordList)
            val bonus = before?.let { familiarity(TypingContext(it).previous, words, own, own.lean(it)) }
            SwipeDecoder(wordList, SwipeLayout.qwerty(1.44f)).guesses(
                i.list("path").map { Point(it.jsonArray[0].jsonPrimitive.double.toFloat(), it.jsonArray[1].jsonPrimitive.double.toFloat()) },
                i.list("times").map { it.jsonPrimitive.double }, extras = words.swipeWords, bonus = bonus,
            ).map { listOf(it.word, it.cost) }
        }
        else -> null
    }

    private fun json(value: Any?): JsonElement = when (value) {
        null, None -> JsonNull
        is JsonElement -> value
        is String -> JsonPrimitive(value)
        is Boolean -> JsonPrimitive(value)
        is Number -> JsonPrimitive(value)
        is List<*> -> JsonArray(value.map(::json))
        is Map<*, *> -> JsonObject(value.entries.associate { it.key as String to json(it.value) })
        else -> fail("can't compare $value")
    }

    /** Numbers may differ in the last digits: the two languages round logarithms differently. */
    private fun same(a: JsonElement, b: JsonElement): Boolean = when {
        a is JsonNull || b is JsonNull -> a == b
        a is JsonArray && b is JsonArray -> a.size == b.size && a.zip(b).all { (x, y) -> same(x, y) }
        a is JsonObject && b is JsonObject -> a.keys == b.keys && a.all { same(it.value, b.getValue(it.key)) }
        a is JsonPrimitive && b is JsonPrimitive -> when {
            a.isString || b.isString -> a == b
            a.booleanOrNull != null -> b.booleanOrNull != null && a.boolean == b.boolean
            else -> b.doubleOrNull != null && abs(a.double - b.double) <= 0.001 * maxOf(1.0, abs(a.double))
        }
        else -> false
    }

    private companion object {
        val search by lazy { EmojiSearch() }
    }
}

private val scripts = mapOf("romanized" to OutputScript.Romanized, "nepali" to OutputScript.Nepali, "hindi" to OutputScript.Hindi)
