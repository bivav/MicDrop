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

    /** Which of the favourites an order asks to type. */
    public sealed interface Found {
        public data class One(val clip: Clip) : Found

        /**
         * It could be more than one, another than the one there is, or one that nothing says what it is. The user picks, and it is
         * called [name] from then on.
         */
        public data class Several(val name: String?) : Found
    }

    /** "Type my home address". Null when it says anything more, or when there is no such favourite: that is for OpenAI. */
    public fun saved(heard: String, texts: List<SavedText>): Found? {
        val (words, wanted, isMine) = asked(heard) ?: return null
        val types = words.any { it in typing }
        if (!types && !isMine) return null
        val named = texts.filter { it.clip.name != null && isAskedFor(it.name, words) }
        named.maxByOrNull { it.name.size }?.let { longest ->
            // "Work 🏠" and "Work 💼" sound the same.
            return if (named.any { it !== longest && it.name == longest.name }) Found.Several(null) else Found.One(longest.clip)
        }

        fun pick(fit: List<SavedText>, name: String? = null): Found? = when (fit.size) {
            0 -> null
            1 -> Found.One(fit.single().clip)
            else -> Found.Several(name)
        }

        fun pick(kind: SavedKind, about: List<String>): Found? {
            val fit = texts.filter { it.kind == kind }
            val name = kind.name(about)
            if (fit.isEmpty()) {
                val unknown = texts.filter { it.isUnknown }
                if (about.isNotEmpty()) pick(unknown.filter { it.start.take(about.size) == about }, name)?.let { return it } // "Home, the third door …"
                // "Write my email" may be one to write.
                return Found.Several(name).takeIf { types && isMine && kind != SavedKind.EMAIL && unknown.isNotEmpty() }
            }
            // Mum's number isn't "my phone number", and the one of the office isn't "my address". The user says so, with a tap.
            if (about.isEmpty()) return pick(fit.filter { !isElsewhere(it) }) ?: Found.Several(name.takeIf { fit.size == 1 })
            pick(fit.filter { it.has(about) }, name)?.let { return it }
            // "home" says little: the only one there is, unless that is called something else.
            val isPlain = about.all { it in plain }
            return (if (isPlain) pick(fit.filter { !isElsewhere(it, about) }, name) else null) ?: Found.Several(name).takeIf { types && isMine }
        }
        SavedKind.said(wanted)?.let { (kind, place) ->
            // "Address in English", "an email to Ram" are more than that.
            val isAll = wanted.drop(place + 1).all { it in after || SavedKind.said(listOf(it)) != null }
            return if (isAll) pick(kind, wanted.take(place)) else null
        }
        if (!types || !isMine) return null
        val about = wanted.filter { it !in after }
        pick(texts.filter { it.has(about) })?.let { return it }
        return if (wanted.lastOrNull() in number && about.all { it in plain }) pick(SavedKind.PHONE, about) else null
    }

    /** Its name or its text says that it is another than their own, or than the one at home. An email at work is still theirs. */
    private fun isElsewhere(text: SavedText, about: List<String> = emptyList()): Boolean {
        val name = text.name.filter { word -> word.characters().any { it.isLetter() } }
        if (!name.all { it in plain || it in homes || it in mine || it in after || SavedKind.said(listOf(it)) != null }) return true
        if (name.any { it == "home" || it in homes }) return false // it may still be near a post office
        return (text.kind == SavedKind.ADDRESS || about.isNotEmpty()) && text.words.any { it in elsewhere }
    }

    /** The same for what OpenAI answered to [heard]: one of the names it was told. Null when it is none of them. */
    public fun savedCalled(name: String, heard: String, texts: List<SavedText>): Found? {
        val meant = texts.filter { text -> text.label?.let { ClipList.soundsSame(it, name) } == true }
        val first = meant.firstOrNull() ?: return null
        // OpenAI was only told "Address", and it may be the one of the office. Or they asked for "Dad's".
        val isIt = first.clip.name != null || !isElsewhere(first) && isAboutThem(heard)
        return if (meant.size == 1 && isIt) Found.One(first.clip) else Found.Several(null)
    }

    /** "Where I live", and not "Dad's number". */
    private fun isAboutThem(heard: String): Boolean =
        owner.findAll(heard.lowercase()).all { it.groupValues[1] in nobody } && ClipList.nameWords(heard).any { it in mine || it in them }

    /** "Passport number": what a text is called that the user picks, when it was asked for as theirs and in a few words. */
    public fun savedName(heard: String): String? {
        val (words, wanted, isMine) = asked(heard) ?: return null
        if (!isMine || words.none { it in typing } || wanted.size !in 1..4) return null
        return SavedKind.said(wanted)?.let { (kind, place) -> kind.name(wanted.take(place)) } ?: capitalized(wanted.joinToString(" "))
    }

    internal fun capitalized(name: String): String = name.takeCharacters(1).uppercase() + name.dropCharacters(1)

    /** Its words, and those that say which text is meant. */
    private fun asked(heard: String): Triple<List<String>, List<String>, Boolean>? {
        val words = ClipList.nameWords(Trigger.command(heard) ?: return null)
        val isMine = words.any { it in mine }
        val wanted = words.filter { it !in typing && it !in beside && it !in mine && !(isMine && it in besideMine) }
        return Triple(words, wanted.map { if (it in homes) "home" else it }, isMine)
    }

    /** [name] and nothing else, apart from words that change nothing. */
    private fun isAskedFor(name: List<String>, words: List<String>): Boolean = words.indices.any { start ->
        if (words.drop(start).take(name.size) != name) return@any false
        val rest = words.take(start) + words.drop(start + name.size)
        val isMine = rest.any { it in mine }
        (isMine || rest.any { it in typing }) && rest.all { it in typing || it in beside || it in mine || isMine && it in besideMine }
    }

    private val typing = setOf(
        "enter", "type", "paste", "put", "insert", "add", "write", "fill", "likho", "likh", "dalo", "daalo", "dal", "daal", "lekha", "lekh",
        "hala", "haal", "लिखो", "लिख", "डालो", "डाल", "लेख", "लेखा", "हाल", "हाला",
    )

    /** Said with it, and changes nothing about which text is meant. */
    private val beside = setOf(
        "please", "can", "could", "you", "just", "now", "the", "this", "in", "into", "here", "down", "box", "field", "input", "text",
        "ka", "ko", "yahan", "yaha", "do", "deu", "karo", "kar", "yaar", "का", "को", "यहाँ", "यहां", "दो", "देऊ", "प्लीज",
    )

    /** Beside "my" these change nothing either. "At" is an "add" that was misheard. */
    private val besideMine = setOf("to", "for", "me", "at", "chat", "message", "conversation", "okay", "ok", "hey")
    private val mine = setOf("my", "our", "mera", "meri", "mere", "mero", "hamro", "hamara", "मेरा", "मेरी", "मेरे", "मेरो", "हाम्रो", "हमारा")
    private val them = setOf(
        "i", "me", "mine", "myself", "we", "us", "main", "mai", "mujhe", "mujhko", "hum", "hume", "ma", "malai", "hami", "hamilai",
        "मैं", "मुझे", "मुझको", "हम", "हमें", "म", "मलाई", "हामी", "हामीलाई",
    )
    private val owner = Regex("""(\p{L}+)['’]s(?![\p{L}\p{M}\p{N}])""")

    /** "It's" belongs to nobody. */
    private val nobody = setOf("it", "that", "this", "what", "where", "here", "there", "how", "let")
    private val number = setOf("number", "no", "नंबर", "नम्बर")

    /** After what it is: "email address", "UPI ID", "phone number". */
    private val after = number + setOf("address", "id", "details", "detail", "code", "card", "message", "reply", "note")

    /** Before it, when there may be only one. */
    private val plain = setOf("home", "own", "personal", "full", "whole", "complete", "current")
    private val homes = setOf("house", "ghar", "घर")
    private val elsewhere = setOf("office", "work", "shop")

    /** What OpenAI makes of any other order. */
    public enum class Place(internal val word: String) {
        REPLACE("replace"), UNDO("undo"), REDO("redo"), SAVED("saved"), NOT_SAVED("not_saved"), NO_TEXT("no_text"), CANNOT("cannot"), DICTATION("dictation"),
    }

    /** [text]: all that is in the box from now on, or with [Place.SAVED] the name of a saved text. Empty for the others. */
    public data class Result(val place: Place, val text: String = "")

    // Asking

    internal fun user(heard: String, text: String): String =
        "<order>\n$heard\n</order>\n" + if (text.isEmpty()) "<no_text>The box is empty.</no_text>" else "<text>\n$text\n</text>"

    /** [saved]: the names of the saved texts. */
    internal fun system(writesIn: WritingLanguage?, names: List<String> = emptyList(), saved: List<String> = emptyList()): String {
        val language = writesIn?.let { "\n\n" + Prompts.orderLanguage.replace("{language}", it.title) }.orEmpty()
        val order = SpokenNames.told(Prompts.order + language, names)
        if (saved.isEmpty()) return order
        return order + (if (order.endsWith("\n")) "\n" else "\n\n") + Prompts.orderSaved + "\n" + saved.joinToString("\n")
    }

    /** How the choice of a saved text begins. Its name follows. */
    private const val SAVED_CHOICE = "saved: "

    /** OpenAI takes up to a thousand choices. */
    private const val MOST_SAVED = 200

    /** The form the answer has to have, in OpenAI's words. Each saved text is a choice of its own, so that it can't be none of them. */
    internal fun form(saved: List<String> = emptyList()): Form {
        val places = Place.entries.filter { it != Place.SAVED }.map { it.word } + saved.take(MOST_SAVED).map { SAVED_CHOICE + it }
        return Form(Form.Named(Form.Schema(mapOf("place" to Form.Field(places), "text" to Form.Field()))))
    }

    @Serializable
    internal class Form(@SerialName("json_schema") val named: Named, val type: String = "json_schema") {
        @Serializable
        class Named(val schema: Schema, val name: String = "order", val strict: Boolean = true)

        @Serializable
        class Schema(
            val properties: Map<String, Field>,
            val type: String = "object",
            val required: List<String> = listOf("place", "text"),
            val additionalProperties: Boolean = false,
        )

        @Serializable
        class Field(@SerialName("enum") val values: List<String>? = null, val type: String = "string")
    }

    @Serializable
    private class Answer(val place: String, val text: String)

    /** Null when it is no answer, or says to write nothing. */
    internal fun result(reply: String): Result? {
        val answer = try {
            JsonFile.json.decodeFromString<Answer>(reply)
        } catch (_: SerializationException) {
            return null
        }
        if (answer.place.startsWith(SAVED_CHOICE)) return Result(Place.SAVED, answer.place.removePrefix(SAVED_CHOICE))
        val place = Place.entries.find { it.word == answer.place && it != Place.SAVED } ?: return null
        if (place != Place.REPLACE) return Result(place)
        return answer.text.trimmed().ifEmpty { null }?.let { Result(place, it) }
    }
}
