package com.bivav.micdrop.core

import com.bivav.micdrop.core.generated.Prompts
import java.io.File
import kotlinx.serialization.EncodeDefault
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.JsonTransformingSerializer
import kotlinx.serialization.json.contentOrNull

@OptIn(ExperimentalSerializationApi::class)
@Serializable
public data class AppSettings(
    /** How the next dictation is written: chosen on the keyboard or in the app. */
    @EncodeDefault // a file without it is an old one
    val style: WritingStyle = WritingStyle.BALANCED,
    /** The user's own words for how Polish writes a dictation. */
    val customPrompt: String = "",
    val maxRecordingSeconds: Int = 120,
    /** Sliding across the letters of a word types it. */
    val swipeTyping: Boolean = true,
    /** Text that is copied is kept in [ClipboardStore]. */
    val keepsClipboard: Boolean = false,
    /** What was said stays in [HistoryStore]. Off, it is deleted once it is typed. */
    val keepsHistory: Boolean = true,
    /** Raw is typed while it is said. OpenAI asks about four times as much for that as for a recording, so it is off at first. */
    val typesRawLive: Boolean = false,
    /** What is said in any language is written in this one, in every style. Null: in the language it was said in. */
    val writesIn: WritingLanguage? = null,
    /** Names a dictation should spell right, see [SpokenNames]. */
    val names: List<String> = emptyList(),
    /** The keyboard opens as only its bar, for who hardly types. */
    val withoutKeys: Boolean = false,
    /** The keyboard listens as soon as it opens, and writes at every pause. */
    val listensByItself: Boolean = false,
    /** A whistle does what the Return key does. */
    val whistlePressesReturn: Boolean = false,
) {
    public val hasCustomPrompt: Boolean get() = customPrompt.isNotBlank()

    /**
     * Whether the sound goes to OpenAI while it is said. If not, the recording goes there at the end: also when it is written
     * in another language than it was said in.
     */
    public fun typesLive(isRaw: Boolean): Boolean = isRaw && typesRawLive && writesIn == null

    /** What the speech model should expect. None when everything is written in one language: then any other can be spoken. */
    internal val languages: List<String> get() = if (writesIn == null) Prompts.spokenLanguages.split(", ") else emptyList()

    /** What a dictation is written in: what was [asked] at its end, or else the language they all are. */
    public fun script(asked: OutputScript?): OutputScript? = when {
        writesIn == null -> asked
        asked == OutputScript.Romanized -> OutputScript.Always(WritingLanguage.ENGLISH) // "… in English": here that is the language, not only its letters
        else -> asked ?: OutputScript.Always(writesIn)
    }

    /**
     * The instructions for a dictation that ended with a language command ([asked]), or with none (null). [isRaw]: with Raw or
     * a held mic, which only ask for one when it is always written in one language. All of them have the names.
     */
    public fun prompt(asked: OutputScript?, isRaw: Boolean = false): String {
        val script = script(asked)
        val prompt = when {
            isRaw -> CleanupPrompt.raw(script ?: OutputScript.Romanized)
            hasCustomPrompt && style != WritingStyle.BALANCED -> CleanupPrompt.custom(customPrompt, script)
            else -> CleanupPrompt.prompt(style, script ?: OutputScript.Romanized)
        }
        return SpokenNames.told(prompt, names)
    }

    public companion object {
        /** What can be picked for [maxRecordingSeconds]. */
        public val recordingLengths: List<Int> = listOf(30, 60, 120, 300)
    }
}

/** [AppSettings] in a file. */
public class SettingsStore(directory: File) {
    private val file = JsonFile(File(directory, "settings.json"), Upgrading)
    private val dropped = File(directory, "mic-dropped")

    /**
     * The user dropped the mic that listens by itself: it stays away until it is called back, also when the keyboard was ended in
     * between. Not a setting: turning that off forgets it. @throws IOException when it can't be kept
     */
    public var isMicDropped: Boolean
        get() = dropped.exists()
        set(isDropped) {
            if (isDropped) dropped.apply { parentFile?.mkdirs() }.writeBytes(ByteArray(0)) else dropped.delete()
        }

    public fun load(): AppSettings = file.read() ?: AppSettings()

    public fun update(change: (AppSettings) -> AppSettings): AppSettings =
        file.update { change(it ?: AppSettings()) }.also { if (!it.listensByItself) dropped.delete() }
}

/** Files from before the three styles: there were four, and a custom prompt wrote every dictation. Now it is Polish's. */
private object Upgrading : JsonTransformingSerializer<AppSettings>(AppSettings.serializer()) {
    override fun transformDeserialize(element: JsonElement): JsonElement {
        if (element !is JsonObject || "style" in element) return element
        fun text(name: String) = (element[name] as? JsonPrimitive)?.contentOrNull.orEmpty()
        val isPolish = text("customPrompt").isNotBlank() || text("cleanupLevel") == "POLISHED"
        val style = if (isPolish) WritingStyle.POLISH else WritingStyle.BALANCED
        return JsonObject(element + ("style" to JsonPrimitive(style.name)))
    }
}
