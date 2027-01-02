package com.bivav.micdrop.keyboard

import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.ClipboardStore
import com.bivav.micdrop.core.DictationPipeline
import com.bivav.micdrop.core.EmojiHistory
import com.bivav.micdrop.core.EmojiHistoryStore
import com.bivav.micdrop.core.EmojiTone
import com.bivav.micdrop.core.HistoryStore
import com.bivav.micdrop.core.LearnedWordsStore
import com.bivav.micdrop.core.LiveLine
import com.bivav.micdrop.core.OpenAIClient
import com.bivav.micdrop.core.SettingsStore
import com.bivav.micdrop.core.SwipeWords
import com.bivav.micdrop.core.WritingLanguage
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Strings
import java.io.File
import java.io.IOException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/** What the keyboard needs from the phone. */
class Phone(
    /** Where the app keeps what is never backed up. */
    val directory: File,
    val recorder: Recorder,
    val feedback: Feedback,
    val client: OpenAIClient,
    val words: SwipeWords,
    val hasKey: () -> Boolean,
    val hasMicrophone: () -> Boolean,
    /** Milliseconds on a clock that never jumps. */
    val uptime: () -> Long,
    val clipboard: PhoneClipboard,
    /** For Raw, when it is typed while it is said. */
    val liveLine: (names: List<String>) -> LiveLine = client::liveLine,
    /** The phone's personal dictionary. Can take a moment, so it is read in the background. */
    val shortcuts: () -> List<Shortcut> = { emptyList() },
    /** Milliseconds since 1970. */
    val now: () -> Long = System::currentTimeMillis,
    /** Where it keeps the rest. */
    val kept: File = directory,
)

/**
 * What the keyboard does. The views call it and show [state]. It knows nothing of Android, so its tests run on a
 * computer. Everything happens on the main thread; only files, OpenAI and looking up words don't.
 */
class KeyboardController(private val phone: Phone, private val scope: CoroutineScope, files: CoroutineDispatcher, background: CoroutineDispatcher) {
    val state = KeyboardState()
    private val feedback = phone.feedback
    private val settings = SettingsStore(phone.kept)
    private val emojiStore = EmojiHistoryStore(phone.kept)
    private val words = WordSuggester(phone.words, LearnedWordsStore(phone.kept), background, { settings.load().names }, phone.shortcuts)
    private val history = HistoryStore(File(phone.kept, HISTORY_FOLDER))
    private val box = TextBox(scope)
    val typing = Typing(box, state, words, scope, background, feedback, phone.uptime)
    val styles: Styles = Styles(
        box, state, typing, words, phone.client, scope, phone.uptime, show = { text, time -> dictation.show(text, time) }, setStyle = ::setStyle,
        names = { settings.load().names },
    )
    private val undoing = Undoing(box, state, typing, styles)
    val dictation: Dictation = Dictation(
        box, state, typing, styles, Orders(box, typing, undoing, phone.client), phone.recorder, phone.liveLine, history, settings,
        pipeline = { DictationPipeline(phone.client, history, it) },
        scope = scope, files = files, uptime = phone.uptime, now = phone.now,
    )
    private val fixing = Fixing(box, state, typing, phone.client, scope, dictation::show)
    private val clipStore = ClipboardStore(phone.directory)
    val clips = Clips(
        state, typing, Copies(phone.clipboard, settings, clipStore, phone.now), settings, clipStore, scope, files, phone.now, go = ::go,
    )

    var emojiHistory = EmojiHistory()
        private set

    init {
        typing.onEdit = {
            styles.end()
            fixing.cancel()
            undoing.close()
        }
        dictation.onStart = typing.onEdit
        dictation.onRest = ::checkSetup
        dictation.onTyped = { if (state.screen.value == Screen.MIC) state.screen.value = Screen.KEYS }
        // Opening on the mic, a dictation started on the keys brings Mochi back to the key area, where it listens.
        dictation.listensOn = { if (state.status.value.opensOnMic && micCanHelp && state.draft.value == null) Screen.MIC else Screen.KEYS }
        box.onChange = { textChanged(wasLearning = box.kind.learns) }
    }

    // The keyboard and the text box

    /** The keyboard came up. */
    fun opened() {
        val now = settings.load()
        useSettings(now)
        typing.swiping.isOn = now.swipeTyping
        state.withoutKeys.value = state.withoutKeys.value.copy(isOn = now.withoutKeys)
        emojiHistory = emojiStore.load()
        clips.opened(now.keepsClipboard)
        checkSetup()
        dictation.opened()
        if (state.status.value.opensOnMic && mayOpenOnMic) state.screen.value = Screen.MIC
        else if (state.screen.value == Screen.MIC) state.screen.value = Screen.KEYS // shown again, now without a key, say
        scope.launch {
            words.refresh() // the app may have changed them
            typing.swiping.prepare()
        }
        if (phone.hasKey()) scope.launch { phone.client.warmUp() }
    }

    /** It went away. */
    fun closed() {
        clips.closed()
        state.screen.value = Screen.KEYS
        state.withoutKeys.value = state.withoutKeys.value.copy(hasKeysOpen = false)
        dictation.closed()
        typing.onEdit()
        box.forgetEdits()
        typing.close()
    }

    /** The user is in a text box. [isSame]: the app started the same one afresh. */
    fun openBox(connection: Connection?, kind: BoxKind, isSame: Boolean, start: Int, end: Int) {
        val wasLearning = box.kind.learns
        if (!isSame) undoing.close()
        val isNew = !isSame || kind.isNumeric != box.kind.isNumeric // or one on the same web page
        if (isNew && state.draft.value == null) state.keys.value = state.keys.value.copy(page = if (kind.isNumeric) 1 else 0)
        box.open(connection, kind, isSame, start, end)
        state.keys.value = state.keys.value.copy(returnLabel = kind.returnLabel, returnIsPrimary = kind.returnIsPrimary)
        textChanged(wasLearning)
        state.status.value = state.status.value.copy(isPassword = kind.isPassword)
        if (kind.isPassword) clips.leave()
        checkSetup()
        if (state.screen.value == Screen.MIC && !micCanHelp) state.screen.value = Screen.KEYS
    }

    /** Not for a password, a number or an address, and only once the mic can be used. */
    private val micCanHelp: Boolean get() = box.kind.holdsWriting && state.status.value.mic !is Mic.NeedsSetup

    /** Also not while a copied text is edited, or a dictation is under way: the keys are there for it. */
    private val mayOpenOnMic: Boolean get() = micCanHelp && state.draft.value == null && !state.status.value.isBusy

    /** ⌨ on the big mic: also while it listens, which goes on in the strip. */
    fun showKeys() {
        feedback.button()
        go(Screen.KEYS)
    }

    fun closeBox() {
        val wasLearning = box.kind.learns
        typing.stopDeleting()
        box.close()
        textChanged(wasLearning)
    }

    fun cursorMoved(oldStart: Int, start: Int, end: Int) = box.cursorMoved(oldStart, start, end)

    private fun textChanged(wasLearning: Boolean) {
        styles.textChanged()
        typing.textChanged(wasLearning)
        undoing.textChanged()
    }

    /** Turns the mic off, with the reason, while something it needs is missing. */
    private fun checkSetup() {
        val status = state.status.value
        if (status.isBusy) return // never interrupts a dictation
        val missing = when {
            box.kind.isPassword -> Strings.Message.privateBox
            !phone.hasKey() -> Strings.Message.addKey
            !phone.hasMicrophone() -> Strings.Message.allowMicrophone
            else -> null
        }
        if (missing != null) state.status.value = status.copy(mic = Mic.NeedsSetup(missing))
        else if (status.mic is Mic.NeedsSetup) state.status.value = status.copy(mic = Mic.Idle)
    }

    fun showGlobe(shows: Boolean) {
        state.keys.value = state.keys.value.copy(showsGlobe = shows)
    }

    // Keys

    fun returnKey() {
        when {
            state.screen.value == Screen.EMOJI_SEARCH -> closeEmojiSearch()
            state.draft.value != null -> typing.newLine()
            box.kind.returnActs -> {
                typing.onEdit()
                box.pressReturn()
            }
            else -> typing.newLine()
        }
    }

    // Styles, Fix, Undo

    /**
     * The pill: Raw → Balanced → Polish. It is read when a dictation ends. One that is already running can't become Raw, and
     * one that is starting may be Raw and stay it.
     */
    fun nextStyle() {
        val status = state.status.value
        if (status.isStarting) return
        feedback.button()
        setStyle(status.style.next(withRaw = !status.isBusy))
    }

    private fun setStyle(style: WritingStyle) {
        if (style == state.status.value.style) return
        state.status.value = state.status.value.copy(style = style)
        ignoringFullStorage { settings.update { it.copy(style = style) } }
    }

    private fun useSettings(settings: AppSettings) {
        state.status.value = state.status.value.copy(style = settings.style, writesIn = settings.writesIn, opensOnMic = settings.opensOnMic && !settings.withoutKeys)
    }

    /** The star. */
    fun openStyles() {
        feedback.button()
        undoing.close()
        styles.open()
    }

    /** The three dots. */
    fun openMenu() {
        feedback.button()
        undoing.open()
    }

    fun closeMenu() = undoing.close()

    /** The app opens on them, over the one that is typed in. */
    fun leaveForSettings() {
        feedback.button()
        undoing.close()
    }

    /** "Always write in", in the menu. */
    fun showLanguages() {
        feedback.button()
        undoing.showLanguages()
    }

    /** What every dictation is written in from now on. Null: in the language it is said in. */
    fun write(language: WritingLanguage?) {
        feedback.button()
        undoing.close()
        if (language == state.status.value.writesIn) return
        state.status.value = state.status.value.copy(writesIn = language)
        ignoringFullStorage { settings.update { it.copy(writesIn = language) } }
    }

    fun fix() {
        feedback.button()
        undoing.close()
        fixing.fix()
    }

    /** Clipboard, in the menu. */
    fun openClipboard() {
        feedback.button()
        clips.show()
    }

    fun undo() {
        feedback.button()
        undoing.walk(isBack = true)
    }

    fun redo() {
        feedback.button()
        undoing.walk(isBack = false)
    }

    // Without keys

    /** The first button of a keyboard without keys. With the emoji open it puts those away too. */
    fun tapKeys() {
        if (!state.offersKeys) return
        feedback.button()
        undoing.close()
        val opens = state.isBare
        state.withoutKeys.value = state.withoutKeys.value.copy(hasKeysOpen = opens)
        if (state.screen.value == Screen.EMOJI) hideEmoji()
    }

    // Emoji

    fun showEmoji() = go(Screen.EMOJI)

    /** ABC on the emoji panel. */
    fun hideEmoji() {
        go(if (state.draft.value == null) Screen.KEYS else Screen.CLIPBOARD_EDIT)
        typing.showPage(0)
    }

    fun searchEmoji() = go(Screen.EMOJI_SEARCH)

    fun closeEmojiSearch() {
        if (state.screen.value == Screen.EMOJI_SEARCH) go(Screen.EMOJI)
    }

    private fun go(screen: Screen) {
        undoing.close()
        val searchChanges = (state.screen.value == Screen.EMOJI_SEARCH) != (screen == Screen.EMOJI_SEARCH)
        state.screen.value = screen
        if (searchChanges) typing.targetChanged()
    }

    /** Into the app, while searching too, or into the copied text that is being edited. */
    fun typeEmoji(emoji: String) {
        typing.insert(emoji)
        if (!box.kind.isPrivate) saveEmoji(emojiHistory.using(emoji))
    }

    /** Picked from the skin tones: typed, and remembered for this emoji. */
    fun typeEmoji(base: String, tone: EmojiTone?) {
        if (!box.kind.isPrivate) saveEmoji(emojiHistory.withTone(tone, base))
        typeEmoji(tone?.apply(base) ?: base)
    }

    private fun saveEmoji(changed: EmojiHistory) {
        emojiHistory = changed
        ignoringFullStorage { emojiStore.save(changed) }
    }

    private inline fun ignoringFullStorage(save: () -> Unit) {
        try {
            save()
        } catch (_: IOException) {
            // It stays as it was.
        }
    }

    companion object {
        /** Inside the app's folder. */
        const val HISTORY_FOLDER = "history"
    }
}
