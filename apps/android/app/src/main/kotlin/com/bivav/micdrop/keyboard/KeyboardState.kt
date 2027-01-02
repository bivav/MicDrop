package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.LanguageCommand
import com.bivav.micdrop.core.OutputScript
import com.bivav.micdrop.core.ShiftState
import com.bivav.micdrop.core.WritingLanguage
import com.bivav.micdrop.core.WritingStyle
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

    /** The same for this moment. 0 while nobody listens. */
    val voice: Float get() = if (status.value.isListening) levels.value.takeLast(2).average().toFloat() else 0f

    val withoutKeys = Observed(WithoutKeys())

    /** Only the bar is there. In a password box the mic is off, so that one has the keys. */
    val isBare: Boolean get() = withoutKeys.value.run { isOn && !hasKeysOpen } && !status.value.isPassword

    /** The bar has the button that brings all the keys, or puts them away. The clipboard has its own way back in that place. */
    val offersKeys: Boolean
        get() = withoutKeys.value.isOn && !status.value.isPassword && (screen.value == Screen.KEYS || screen.value == Screen.EMOJI) && draft.value == null

    /** The strip shows suggestions: something is typed, and no message or row needs the space. */
    val showsSuggestions: Boolean
        get() = with(status.value) {
            isTyping && !isBare && row == null && !isBusy && (mic == Mic.Idle || mic is Mic.NeedsSetup) && screen.value == Screen.KEYS
        }

    /**
     * The strip has room for the three dots. Not in password boxes. Undo needs no mic, but before that is set up, what is
     * missing has the strip unless something is typed.
     */
    val offersMenu: Boolean
        get() = with(status.value) { !isPassword && !isStarting && (mic == Mic.Idle || mic is Mic.NeedsSetup && showsSuggestions) } &&
            screen.value != Screen.CLIPBOARD && draft.value == null

    /** The emoji panel has room for the search and the clipboard. They wait while a dictation is under way: the strip shows it. */
    val offersSearch: Boolean get() = draft.value == null && !status.value.isBusy

    companion object {
        const val LEVELS = 12
    }
}

/**
 * What stands in for the keys, if anything. Emoji search and editing a copied text keep the letters, which then type into
 * those. While editing, the emoji panel can stand in for the letters.
 */
enum class Screen { KEYS, EMOJI, EMOJI_SEARCH, CLIPBOARD, CLIPBOARD_EDIT }

/** A keyboard without keys, for who hardly types. */
data class WithoutKeys(
    val isOn: Boolean = false,
    /** Its first button brought all of them, until it is tapped again or the keyboard closes. */
    val hasKeysOpen: Boolean = false,
)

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

/** The row for the dictation just typed, or for what is in the box: ✕ · Raw · Balanced · Polish. */
data class StyleRow(
    /** The words as they were said, and as they were written first. */
    val raw: String,
    val written: String,
    /** "… in Nepali" or "… in Hindi" was said at the end, or it is always one language: so is what the row writes. */
    val script: OutputScript? = null,
    /** They were heard in other letters, and nobody has spelled them in English ones yet but the rules. */
    val heard: LanguageCommand.Parsed? = null,
    /** How they were written first. Null for typed text: nobody wrote that but the user. */
    val first: WritingStyle? = null,
    /** Exactly what went into the text box, until [message] is known. */
    val inserted: String = "",
    /** What is chosen. */
    val way: WritingStyle? = null,
    /** The message is being rewritten. */
    val isWorking: Boolean = false,
    /** Once something was rewritten. */
    val message: Rewritten? = null,
    /**
     * What was written for Balanced, and for Polish, there each one a step further. Coming back to one shows its last. Only
     * here, and gone with the row.
     */
    val versions: Map<WritingStyle, List<String>> = emptyMap(),
    /** The star opened it, for text that was typed by hand. There Raw is the text as it was typed. */
    val isTyped: Boolean = false,
    /** The box and the text around the cursor. */
    val place: TextBox.Place,
)

/** The whole message, as it is in the text box. */
data class Rewritten(
    val text: String,
    val beforeCursor: Int,
    /** The same with the dictation as it was said. */
    val raw: String,
    /** The same as it was written first: where Polish starts. */
    val start: String,
    /** The same with other words for the dictation. As it was when it isn't clear where that is. */
    val written: (words: String) -> String,
    /** Only the user's keys wrote it: its words are learned, as they are in the end. */
    val isHandTyped: Boolean,
)

/** The three dots are open. */
data class Menu(
    val canUndo: Boolean,
    val canRedo: Boolean,
    /** What to always write in stands in for the rest of it. */
    val showsLanguages: Boolean = false,
)

data class Status(
    val mic: Mic = Mic.Idle,
    /** From the tap on the mic until it records. Nothing may look as if it listens yet. */
    val isStarting: Boolean = false,
    /** How the next dictation is written: what was chosen last, in the row, on the pill or in the app. */
    val style: WritingStyle = WritingStyle.BALANCED,
    /** What every dictation is written in: chosen behind the three dots or in the app. Null: in the language it is said in. */
    val writesIn: WritingLanguage? = null,
    /** There are words in the box that Fix can correct and the star can polish. */
    val canRewrite: Boolean = false,
    val isFixing: Boolean = false,
    /** Something was typed in this box and is still there. */
    val isTyping: Boolean = false,
    val row: StyleRow? = null,
    val menu: Menu? = null,
    /** The cursor is in a password box. */
    val isPassword: Boolean = false,
    /** Whether it listens by itself just now, and hears somebody talk. */
    val own: Own = Own.OFF,
    /** It listened by itself until the mic was tapped: Mochi drops, as after every dictation. */
    val isTappedOff: Boolean = false,
    /** The microphone is on, but only for a whistle. */
    val hearsWhistles: Boolean = false,
    /** So many sentences are being written, while it may already listen to the next one. */
    val sentences: Int = 0,
) {
    /** A dictation is under way that somebody asked for. */
    val isDictating: Boolean get() = isStarting || mic is Mic.Recording || mic == Mic.Processing

    /** That, or something is said or written without a tap. ✕ drops it. */
    val isBusy: Boolean get() = isDictating || own == Own.TALKING || sentences > 0

    /** Mochi sits in the mic. */
    val isListening: Boolean get() = mic is Mic.Recording || own != Own.OFF

    /** While it only waits for somebody to talk, Mochi is enough. */
    val showsWave: Boolean get() = mic is Mic.Recording || own == Own.TALKING

    /** The row or Fix is changing the message. Then nothing else does. */
    val isWriting: Boolean get() = isFixing || row?.isWorking == true
    val canFix: Boolean get() = canRewrite && !isFixing && row == null && mic == Mic.Idle && !isStarting

    /** What the pill shows. */
    val shownStyle: WritingStyle get() = if ((mic as? Mic.Recording)?.isRaw == true) WritingStyle.RAW else style
}
