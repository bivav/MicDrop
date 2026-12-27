package com.bivav.micdrop.core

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
) {
    public val hasCustomPrompt: Boolean get() = customPrompt.isNotBlank()

    /** The instructions for a dictation that ended with a language command ([script]), or with none (null). */
    public fun prompt(script: OutputScript?): String =
        if (hasCustomPrompt && style != WritingStyle.BALANCED) CleanupPrompt.custom(customPrompt, script)
        else CleanupPrompt.prompt(style, script ?: OutputScript.ROMANIZED)

    public companion object {
        /** What can be picked for [maxRecordingSeconds]. */
        public val recordingLengths: List<Int> = listOf(30, 60, 120, 300)
    }
}

/** [AppSettings] in a file. */
public class SettingsStore(directory: File) {
    private val file = JsonFile(File(directory, "settings.json"), Upgrading)

    public fun load(): AppSettings = file.read() ?: AppSettings()

    public fun update(change: (AppSettings) -> AppSettings): AppSettings = file.update { change(it ?: AppSettings()) }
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
