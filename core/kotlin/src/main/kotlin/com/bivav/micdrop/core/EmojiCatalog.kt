package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.EmojiData
import com.bivav.micdrop.core.generated.Strings
import java.io.File
import kotlinx.serialization.Serializable

/** Every emoji by category, in the order of Apple's emoji keyboard. */
public enum class EmojiCategory(public val title: String, data: String) {
    PEOPLE(Strings.Emoji.people, EmojiData.people),
    NATURE(Strings.Emoji.nature, EmojiData.nature),
    FOOD(Strings.Emoji.food, EmojiData.food),
    ACTIVITY(Strings.Emoji.activity, EmojiData.activity),
    TRAVEL(Strings.Emoji.travel, EmojiData.travel),
    OBJECTS(Strings.Emoji.objects, EmojiData.objects),
    SYMBOLS(Strings.Emoji.symbols, EmojiData.symbols),
    FLAGS(Strings.Emoji.flags, EmojiData.flags),
    ;

    /** All of them. An app leaves out what the phone can't draw. */
    public val emoji: List<String> = data.tokens()
}

/** A skin tone, light to dark. */
public enum class EmojiTone {
    LIGHT, MEDIUM_LIGHT, MEDIUM, MEDIUM_DARK, DARK;

    private val codePoint get() = 0x1F3FB + ordinal

    /** [emoji] (without a tone) in this tone. Unchanged when it has none. */
    public fun apply(emoji: String): String {
        if (!isSupported(emoji)) return emoji
        val out = StringBuilder()
        var toned = false // the code point just added got a tone, which replaces its emoji-style selector
        emoji.codePoints().toArray().forEachIndexed { i, c ->
            if (toned && c == EMOJI_STYLE) {
                toned = false
            } else {
                out.appendCodePoint(c)
                // Two people holding hands: the handshake between them takes no tone of its own.
                toned = c in bases && (i == 0 || c != HANDSHAKE)
                if (toned) out.appendCodePoint(codePoint)
            }
        }
        return out.toString()
    }

    public companion object {
        private const val HANDSHAKE = 0x1F91D
        private const val EMOJI_STYLE = 0xFE0F

        /** What takes a tone: people, hands and other body parts. */
        private val bases = EmojiData.toneBases.codePoints().toArray().toSet()
        private val withoutTones = EmojiData.withoutTones.tokens().toSet()

        public fun isSupported(emoji: String): Boolean = emoji !in withoutTones && emoji.codePoints().anyMatch { it in bases }
    }
}

/** Recently used emoji and the skin tone last picked for each, kept on the phone only. */
@Serializable
public data class EmojiHistory(
    /** As typed (with their tone), latest first. */
    val recents: List<String> = emptyList(),
    /** Emoji without a tone → the tone's place in [EmojiTone]. */
    private val tones: Map<String, Int> = emptyMap(),
) {
    public fun using(emoji: String): EmojiHistory = copy(recents = (listOf(emoji) + (recents - emoji)).take(MAX_RECENTS))

    /** Remembers the tone for [base]. Null goes back to yellow. */
    public fun withTone(tone: EmojiTone?, base: String): EmojiHistory =
        copy(tones = if (tone == null) tones - base else tones + (base to tone.ordinal))

    public fun tone(base: String): EmojiTone? = tones[base]?.let(EmojiTone.entries::getOrNull)

    /** [base] in the tone last picked for it. */
    public fun preferred(base: String): String = tone(base)?.apply(base) ?: base

    public companion object {
        public const val MAX_RECENTS: Int = 40
    }
}

/** [EmojiHistory] in a file. */
public class EmojiHistoryStore(directory: File) {
    private val file = JsonFile(File(directory, "emoji.json"), EmojiHistory.serializer())

    public fun load(): EmojiHistory = file.read() ?: EmojiHistory()

    public fun save(history: EmojiHistory) {
        file.update { history }
    }
}
