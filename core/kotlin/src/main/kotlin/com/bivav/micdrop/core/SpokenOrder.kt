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
        @SerialName("undo") UNDO("undo"),
        @SerialName("redo") REDO("redo"),
        @SerialName("no_text") NO_TEXT("no_text"),
        @SerialName("cannot") CANNOT("cannot"),
        @SerialName("dictation") DICTATION("dictation"),
    }

    /** [text]: all that is in the box from now on. Empty unless [place] is [Place.REPLACE]. */
    public data class Result(val place: Place, val text: String = "")

    // Asking

    internal fun user(heard: String, text: String): String =
        "<order>\n$heard\n</order>\n" + if (text.isEmpty()) "<no_text>The box is empty.</no_text>" else "<text>\n$text\n</text>"

    internal fun system(writesIn: WritingLanguage?, names: List<String> = emptyList()): String {
        val language = writesIn?.let { "\n\n" + Prompts.orderLanguage.replace("{language}", it.title) }.orEmpty()
        return SpokenNames.told(Prompts.order + language, names)
    }

    /** The form the answer has to have, in OpenAI's words. */
    @Serializable
    internal class Form(val type: String = "json_schema", @SerialName("json_schema") val named: Named = Named()) {
        @Serializable
        class Named(val name: String = "order", val strict: Boolean = true, val schema: Schema = Schema())

        @Serializable
        class Schema(
            val type: String = "object",
            val properties: Map<String, Field> = mapOf("place" to Field(values = Place.entries.map { it.word }), "text" to Field()),
            val required: List<String> = listOf("place", "text"),
            val additionalProperties: Boolean = false,
        )

        @Serializable
        class Field(val type: String = "string", @SerialName("enum") val values: List<String>? = null)
    }

    @Serializable
    private class Answer(val place: Place, val text: String)

    /** Null when it is no answer, or says to write nothing. */
    internal fun result(reply: String): Result? {
        val answer = try {
            JsonFile.json.decodeFromString<Answer>(reply)
        } catch (_: SerializationException) {
            return null
        }
        if (answer.place != Place.REPLACE) return Result(answer.place)
        return answer.text.trimmed().ifEmpty { null }?.let { Result(Place.REPLACE, it) }
    }
}
