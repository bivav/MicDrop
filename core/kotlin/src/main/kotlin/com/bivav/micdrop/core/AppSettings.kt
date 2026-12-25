package com.bivav.micdrop.core

import java.io.File
import kotlinx.serialization.Serializable

@Serializable
public data class AppSettings(
    val cleanupLevel: CleanupLevel = CleanupLevel.BALANCED,
    /** When it isn't blank, it is used instead of the level's prompt. */
    val customPrompt: String = "",
    val maxRecordingSeconds: Int = 120,
    /** Sliding across the letters of a word types it. */
    val swipeTyping: Boolean = true,
    /** Text that is copied is kept in [ClipboardStore]. */
    val keepsClipboard: Boolean = false,
) {
    public val hasCustomPrompt: Boolean get() = customPrompt.isNotBlank()

    /** The instructions for a dictation that ended with a language command ([script]), or with none (null). */
    public fun prompt(script: OutputScript?): String =
        if (hasCustomPrompt) CleanupPrompt.custom(customPrompt, script)
        else CleanupPrompt.prompt(cleanupLevel, script ?: OutputScript.ROMANIZED)

    public companion object {
        /** What can be picked for [maxRecordingSeconds]. */
        public val recordingLengths: List<Int> = listOf(30, 60, 120, 300)
    }
}

/** [AppSettings] in a file. */
public class SettingsStore(directory: File) {
    private val file = JsonFile(File(directory, "settings.json"), AppSettings.serializer())

    public fun load(): AppSettings = file.read() ?: AppSettings()

    public fun update(change: (AppSettings) -> AppSettings): AppSettings = file.update { change(it ?: AppSettings()) }
}
