package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.CleanupLevel
import com.bivav.micdrop.core.ShiftState
import com.bivav.micdrop.core.generated.Strings

/** A value that tells one listener when it changes. */
class Observed<T>(initial: T) {
    var value: T = initial
        set(new) {
            if (new == field) return
            field = new
            onChange(new)
        }
    var onChange: (T) -> Unit = {}
}

/** What the keyboard shows. The views draw it, and nothing else changes it but the classes in this package. */
class KeyboardState {
    val keys = Observed(Keys())
    val screen = Observed(Screen.KEYS)
    val status = Observed(Status())

    /** Best first. */
    val suggestions = Observed(emptyList<String>())

    /** What is typed in emoji search. It never reaches the app, the suggestions or the learned words. */
    val emojiQuery = Observed("")

    val copied = Observed(Copied())

    /** The copied text that is being edited, if any. What is typed in it reaches nothing else either. */
    val draft = Observed<Draft?>(null)

    /** How strongly somebody spoke in the last moments, 0 to 1, oldest first. */
    val levels = Observed(List(LEVELS) { 0f })

    /** The strip shows suggestions: something is typed, and no message, style chips or Undo needs the space. */
    val showsSuggestions: Boolean
        get() = with(status.value) {
            isTyping && restyle == null && fix == null && (mic == Mic.Idle || mic is Mic.NeedsSetup) && screen.value == Screen.KEYS
        }

    /** The strip has room for the clipboard button: nothing else needs it. */
    val offersClipboard: Boolean
        get() = with(status.value) { mic == Mic.Idle && !isBusy && restyle == null && fix == null && !isPassword } && !showsSuggestions

    companion object {
        const val LEVELS = 12
    }
}

/**
 * What stands in for the keys, if anything. Emoji search and editing a copied text keep the letters, which then type into
 * those. While editing, the emoji panel can stand in for the letters.
 */
enum class Screen { KEYS, VOICE, EMOJI, EMOJI_SEARCH, CLIPBOARD, CLIPBOARD_EDIT }

data class Keys(
    /** 0 letters, 1 symbols, 2 more symbols. */
    val page: Int = 0,
    val shift: ShiftState = ShiftState.OFF,
    val showsGlobe: Boolean = false,
    val returnLabel: String = Strings.Key.returnKey,
    /** Return is the main thing to do here (send, search): it is drawn in the accent colour. */
    val returnIsPrimary: Boolean = false,
)

sealed interface Mic {
    data object Idle : Mic

    /** Dictation isn't possible yet, and why. */
    data class NeedsSetup(val message: String) : Mic
    data class Recording(val seconds: Int, val isRaw: Boolean) : Mic
    data object Processing : Mic

    /** Shown for a moment. */
    data class Message(val text: String) : Mic
}

/** How a dictation is written: as it was said, or at a cleanup level. */
enum class Style(val level: CleanupLevel?, val title: String) {
    RAW(null, Strings.Level.raw),
    LIGHT(CleanupLevel.LIGHT, CleanupLevel.LIGHT.title),
    BALANCED(CleanupLevel.BALANCED, CleanupLevel.BALANCED.title),
    POLISHED(CleanupLevel.POLISHED, CleanupLevel.POLISHED.title),
    ;

    companion object {
        fun of(level: CleanupLevel): Style = entries.first { it.level == level }
    }
}

/** The dictation just typed, which can still be changed to another style. */
data class Restyle(
    val transcript: String,
    /** Exactly what went into the text box. */
    val inserted: String,
    /** Null when a custom prompt wrote it. */
    val selected: Style?,
    val pending: Style? = null,
    /** What each style gave, so that going back is instant and the same. */
    val results: Map<Style, String> = emptyMap(),
    val box: Int = 0,
)

sealed interface Fix {
    data object Fixing : Fix

    /** It is done and can be taken back, until the text changes. */
    data class Undo(val original: String, val fixed: String, val place: TextBox.Place) : Fix
}

data class Status(
    val mic: Mic = Mic.Idle,
    /** From the tap on the mic until it records. Nothing may look as if it listens yet. */
    val isStarting: Boolean = false,
    val level: CleanupLevel = CleanupLevel.BALANCED,
    val hasCustomPrompt: Boolean = false,
    /** There is something for Fix to work on. */
    val canFix: Boolean = false,
    val fix: Fix? = null,
    /** Something was typed in this box and is still there. */
    val isTyping: Boolean = false,
    val restyle: Restyle? = null,
    /** The cursor is in a password box. */
    val isPassword: Boolean = false,
) {
    /** A dictation is under way. */
    val isBusy: Boolean get() = isStarting || mic is Mic.Recording || mic == Mic.Processing
    val levelTitle: String
        get() = if ((mic as? Mic.Recording)?.isRaw == true) Strings.Level.raw else if (hasCustomPrompt) Strings.Level.custom else level.title
}
