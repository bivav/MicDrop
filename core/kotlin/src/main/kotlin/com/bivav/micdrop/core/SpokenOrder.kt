package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Prompts
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException

/**
 * "Mic drop, translate this into English", said to the keyboard: what [Trigger] takes for an order, and what is done about it.
 * The rules are in `shared/features/orders.md`.
 */
public object SpokenOrder {
    /** What can be done without asking OpenAI. */
    public enum class Known {
        UNDO, REDO,

        /** Only "mic drop" was said. */
        NOTHING,
    }

    /** [heard]: the whole sentence. Null when it isn't plainly one of them. */
    public fun known(heard: String): Known? {
        val words = (Trigger.command(heard) ?: return null).lowercase().replace("-", "").words().filter { it !in around }
        return when {
            words.isEmpty() -> Known.NOTHING
            words.size > 1 -> null
            words.single() in undo -> Known.UNDO
            words.single() in redo -> Known.REDO
            else -> null
        }
    }

    private val undo = setOf("undo", "अनडू", "अनडु", "अंडू", "अन्डू", "अन्डु")
    private val redo = setOf("redo", "रीडू", "रिडू", "रीडु", "रिडु")

    /** Said with them, and changes nothing about what they mean. "karo", "gara": do it, in Hindi and Nepali. */
    private val around = setOf(
        "please", "can", "could", "you", "just", "now", "that", "this", "it", "the", "last", "change", "one", "thing",
        "karo", "kar", "do", "kardo", "karna", "gara", "gar", "garnu", "deu", "isko", "yo", "yaar",
        "करो", "कर", "दो", "करना", "गर", "गरा", "गर्नु", "इसको", "यो", "प्लीज",
    )

    /** What OpenAI makes of any other order. */
    @Serializable
    public enum class Place(internal val word: String) {
        @SerialName("replace") REPLACE("replace"),
        @SerialName("add") ADD("add"),
        @SerialName("clear") CLEAR("clear"),
        @SerialName("answer") ANSWER("answer"),
        @SerialName("undo") UNDO("undo"),
        @SerialName("redo") REDO("redo"),
        @SerialName("no_text") NO_TEXT("no_text"),
        @SerialName("cannot") CANNOT("cannot"),
        @SerialName("dictation") DICTATION("dictation"),
    }

    /** [text]: all that is in the box from now on, what is put below it, or the answer to a question about it. Empty for the others. */
    public data class Result(val place: Place, val text: String = "")

    // Asking

    /**
     * The answer only says back the sentence that has "mic drop" in it: it was no order, and would take the place of all the
     * rest.
     */
    public fun isEcho(answer: String, heard: String, saidBefore: String = ""): Boolean {
        fun letters(text: String) = text.lowercase().characters().filter { it.isLetter() || it.isNumber() }
        return letters(answer) in listOf(letters(heard), letters(saidBefore + heard))
    }

    /** "In Hindi", "in Devanagari": then letters of two scripts can be what they want. */
    internal fun asksForLetters(heard: String): Boolean = EnglishLetters.missing(heard) || heard.lowercase().words().any { it in letters }

    private val letters = setOf("hindi", "nepali", "devanagari", "letters", "script", "lipi")

    /**
     * [saidBefore]: what was said right before the order, which is in [text] too. [isWhole]: false when [text] is only the end
     * of a longer one.
     */
    internal fun user(heard: String, text: String, saidBefore: String = "", isWhole: Boolean = true): String {
        val before = if (saidBefore.isEmpty()) "" else "<said_before>\n$saidBefore\n</said_before>\n"
        val part = if (isWhole) "" else " part=\"the end of a longer text\""
        return "<order>\n$heard\n</order>\n$before" + if (text.isEmpty()) "<no_text>The box is empty.</no_text>" else "<text$part>\n$text\n</text>"
    }

    internal fun system(writesIn: WritingLanguage?, names: List<String> = emptyList()): String {
        val language = writesIn?.let { "\n\n" + Prompts.orderLanguage.replace("{language}", it.title) }.orEmpty()
        return SpokenNames.told(Prompts.order + language, names)
    }

    /** With a text, "there is no text" is no answer that OpenAI can give. */
    internal fun form(hasText: Boolean): Form {
        val places = Place.entries.filter { !hasText || it != Place.NO_TEXT }.map { it.word }
        return Form(named = Form.Named(schema = Form.Schema(properties = mapOf("place" to Form.Field(values = places), "text" to Form.Field()))))
    }

    /** The form the answer has to have, in OpenAI's words. */
    @Serializable
    internal class Form(val type: String = "json_schema", @SerialName("json_schema") val named: Named) {
        @Serializable
        class Named(val name: String = "order", val strict: Boolean = true, val schema: Schema)

        @Serializable
        class Schema(
            val type: String = "object",
            val properties: Map<String, Field>,
            val required: List<String> = listOf("place", "text"),
            val additionalProperties: Boolean = false,
        )

        @Serializable
        class Field(val type: String = "string", @SerialName("enum") val values: List<String>? = null)
    }

    /** They come with a text. */
    private val writing = setOf(Place.REPLACE, Place.ADD, Place.ANSWER)

    @Serializable
    private class Answer(val place: Place, val text: String)

    /** Null when it is no answer, or says to write nothing. In an empty box that means that there is nothing to work on. */
    internal fun result(reply: String, isEmptyBox: Boolean = false): Result? {
        val answer = try {
            JsonFile.json.decodeFromString<Answer>(reply)
        } catch (_: SerializationException) {
            return null
        }
        if (answer.place !in writing) return Result(answer.place)
        val text = answer.text.trimmed()
        if (text.isEmpty()) return if (isEmptyBox) Result(Place.NO_TEXT) else null
        return Result(answer.place, text)
    }
}
