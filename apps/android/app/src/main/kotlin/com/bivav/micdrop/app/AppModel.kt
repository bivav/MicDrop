package com.bivav.micdrop.app

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.provider.Settings
import android.view.inputmethod.InputMethodManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.bivav.micdrop.MicDropApplication
import com.bivav.micdrop.core.ApiKeyFormat
import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.Clip
import com.bivav.micdrop.core.ClipList
import com.bivav.micdrop.core.DictationPipeline
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.HistoryStore
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.keyboard.Copies
import java.io.File
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** What the app's screens show. The keyboard changes the same files, so all of it is read again when the app comes up. */
class AppModel(private val app: MicDropApplication) {
    class Setup(
        val isTurnedOn: Boolean = false,
        val isChosen: Boolean = false,
        val hasMicrophone: Boolean = false,
        /** Android no longer asks: it has to be allowed in its settings. */
        val isMicrophoneBlocked: Boolean = false,
        /** Only its last characters. */
        val key: String? = null,
        /** Why OpenAI refused it. */
        val keyProblem: String? = null,
        /** What came of the last change to it. */
        val keyMessage: KeyCheck.Message? = keyProblem?.let { KeyCheck.Message(it, isError = true) },
        val isCheckingKey: Boolean = false,
    ) {
        /** What is still needed before the mic works, one thing at a time. Null when all is done. */
        val next: Step? get() = Step.entries.find { !isDone(it) }

        fun isDone(step: Step): Boolean = when (step) {
            Step.KEYBOARD -> isTurnedOn
            Step.CHOOSE -> isChosen
            Step.MICROPHONE -> hasMicrophone
            Step.KEY -> key != null && keyProblem == null && !isCheckingKey
        }
    }

    private var phone by mutableStateOf(Setup())
    private var key by mutableStateOf<String?>(null)
    private val keyCheck by lazy {
        KeyCheck(File(app.directory, "key-refusal"), Dispatchers.IO) { withContext(Dispatchers.IO) { app.client.validateKey() } }
    }
    private var keyAnswer by mutableStateOf<KeyCheck.Message?>(null)
    val setup: Setup get() {
        // What is wrong with the saved one stays true, until another is saved.
        val problem = keyCheck.problem?.let { KeyCheck.Message(it, isError = true) }
        val message = keyAnswer?.takeIf { it.isError || problem == null } ?: problem
        return Setup(phone.isTurnedOn, phone.isChosen, phone.hasMicrophone, phone.isMicrophoneBlocked, key, keyCheck.problem, message, keyCheck.isChecking)
    }
    var settings by mutableStateOf(AppSettings())
        private set

    /** The keyboard would listen by itself, but the user dropped the mic. */
    var isMicDropped by mutableStateOf(false)
        private set
    var history by mutableStateOf(emptyList<DictationRecord>())
        private set

    /** What was copied, and whether there is anything to clear. */
    var clips by mutableStateOf(ClipList())
        private set
    var canClearClips by mutableStateOf(false)
        private set

    /** Dictations that are being tried again here. */
    var retrying by mutableStateOf(emptySet<String>())
        private set
    private var askedForMicrophone = false

    /** The names of contacts, as suggestions. */
    class Contacts(
        val isOn: Boolean = false,
        /** Android no longer asks: it has to be allowed in its settings. */
        val isBlocked: Boolean = false,
        /** Nobody asked the user yet. */
        val canBeOffered: Boolean = false,
    )

    var contacts by mutableStateOf(Contacts())
        private set
    private var contactsAreBlocked = false

    fun refreshContacts() {
        val names = app.contactNames
        contacts = Contacts(names.isOn, contactsAreBlocked && !names.isAllowed, canBeOffered = !names.isAllowed && !names.wasOffered)
    }

    /** The question is on the screen: once is enough, whatever the answer is. */
    fun contactsWereOffered() {
        app.contactNames.wasOffered = true
        refreshContacts()
    }

    /** The switch. Answers whether Android has to be asked first. */
    fun suggestContacts(isOn: Boolean): Boolean {
        app.contactNames.turn(isOn)
        app.contactNames.wasOffered = true
        refreshContacts()
        return isOn && !app.contactNames.isAllowed
    }

    /** Android asks twice at most. After that it answers no by itself, and doesn't want to be told why any more. */
    fun contactsAnswered(activity: Activity) {
        contactsAreBlocked = !app.contactNames.isAllowed && !activity.shouldShowRequestPermissionRationale(Manifest.permission.READ_CONTACTS)
        refreshContacts()
    }
    private val copies by lazy { Copies(app.clipboard, app.settings, app.clipStore) }

    /** Saves in the order of the changes, so that an older one never wins. */
    private val oneByOne = Dispatchers.IO.limitedParallelism(1)

    /** The app came up, or something that covered it went away. */
    fun refresh(activity: Activity) {
        val keyboards = app.getSystemService(InputMethodManager::class.java)
        val hasMicrophone = app.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        phone = Setup(
            isTurnedOn = keyboards.enabledInputMethodList.any { it.packageName == app.packageName },
            isChosen = Settings.Secure.getString(app.contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD)
                ?.substringBefore('/') == app.packageName,
            hasMicrophone = hasMicrophone,
            isMicrophoneBlocked = !hasMicrophone && askedForMicrophone &&
                !activity.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO),
        )
        refreshContacts()
        app.scope.launch {
            readKey()
            loadSettings()
            readHistory()
        }
        readClips()
    }

    fun microphoneAnswered(activity: Activity) {
        askedForMicrophone = true
        refresh(activity)
    }

    // Settings

    /** The pill on the keyboard changes how it writes, also while the app is open. */
    fun readSettings() {
        app.scope.launch { loadSettings() }
        readClips()
    }

    private suspend fun loadSettings() {
        settings = withContext(oneByOne) { app.settings.load() }
        isMicDropped = withContext(oneByOne) { app.settings.isMicDropped }
    }

    fun change(change: (AppSettings) -> AppSettings) {
        settings = change(settings) // at once, so that a slider follows the finger
        app.scope.launch {
            isMicDropped = withContext(oneByOne) {
                ignoringFullStorage { app.settings.update(change) }
                app.settings.isMicDropped // turning the switch off calls it back
            }
        }
    }

    /** Turned on, it keeps what is on the clipboard now. */
    fun keepClipboard(isOn: Boolean) {
        change { it.copy(keepsClipboard = isOn) }
        lookAtClipboard()
    }

    // The clipboard. The keyboard changes it too, also while the app is open.

    private fun readClips(before: () -> Unit = {}) {
        app.scope.launch {
            withContext(oneByOne) {
                before()
                val now = System.currentTimeMillis()
                app.clipStore.list(now) to app.clipStore.canClear(now)
            }.let { (list, canClear) ->
                clips = list
                canClearClips = canClear
            }
        }
    }

    /** Its page is open: keeps what was copied last, if that wasn't seen yet. */
    fun lookAtClipboard() = readClips { copies.look() }

    fun setFavourite(clip: Clip, isFavourite: Boolean) = changeClips { list, now -> list.withFavourite(clip.id, isFavourite, now) }

    /** An empty one takes its name away. */
    fun setName(clip: Clip, name: String) = changeClips { list, now -> list.withName(clip.id, name, now) }

    /** Copied once more: it is on top the next time the page opens. [clips] stay as they are, or it would leave the finger. */
    fun copied(clip: Clip) {
        if (!settings.keepsClipboard) return
        app.scope.launch(oneByOne) {
            val now = System.currentTimeMillis()
            ignoringFullStorage { app.clipStore.change(now) { it.adding(clip.text, now) } }
        }
    }

    /** One that was written here. */
    fun saveClip(text: String, name: String) = changeClips { list, now -> list.saving(text, name, now) }

    fun delete(clip: Clip) = changeClips { list, _ -> list.without(clip.id) }

    private fun changeClips(change: (ClipList, Long) -> ClipList) = readClips {
        val now = System.currentTimeMillis()
        ignoringFullStorage { app.clipStore.change(now) { change(it, now) } }
    }

    /** All but the favourites. */
    fun clearClipboard() = readClips { ignoringFullStorage { app.clipStore.clear(System.currentTimeMillis()) } }

    // The Dictionary. The keyboard learns also while the app is open.

    /** The learned words as the page shows them. Null until they are read. */
    var learned by mutableStateOf<List<String>?>(null)
        private set

    fun readLearned() = changeLearned {}

    fun changeNames(change: (List<String>) -> List<String>) = change { it.copy(names = change(it.names)) }

    fun forgetLearned(word: String) {
        learned = learned?.minus(word) // at once, under the finger
        changeLearned { app.learnedWords.change { it.removing(word) } }
    }

    fun correctLearned(word: String, typed: String) = changeLearned { app.learnedWords.change { it.correcting(word, typed) } }

    fun clearLearned() = changeLearned { app.learnedWords.clear() }

    /** What is in the user's own words may be learned again. */
    private fun changeLearned(change: () -> Unit) {
        app.scope.launch {
            learned = withContext(oneByOne) {
                ignoringFullStorage(change)
                val names = app.settings.load().names
                ignoringFullStorage { app.learnedWords.allow(names) }
                app.learnedWords.load().shown(app.words, besides = names)
            }
        }
    }

    // The key

    /** Saves [input] and asks OpenAI whether it works. */
    fun saveKey(input: String) = tellAboutKey {
        val key = ApiKeyFormat.normalized(input) ?: return@tellAboutKey KeyCheck.Message(Strings.KeyEntry.wrongFormat, isError = true)
        try {
            withContext(Dispatchers.IO) { app.vault.save(key) }
        } catch (_: IOException) {
            return@tellAboutKey KeyCheck.Message(Strings.KeyEntry.cannotSave, isError = true)
        }
        showKey()
        keyCheck.saved()
    }

    fun deleteKey() = tellAboutKey {
        try {
            withContext(Dispatchers.IO) { app.vault.delete() }
        } catch (_: IOException) {
            return@tellAboutKey KeyCheck.Message(Strings.KeyEntry.cannotDelete, isError = true)
        }
        keyCheck.deleted()
        showKey()
        KeyCheck.Message(Strings.KeyEntry.deleted, isError = false)
    }

    private var keyChange = 0

    /** Shows what came of [change], unless the key was changed again meanwhile. */
    private fun tellAboutKey(change: suspend () -> KeyCheck.Message) {
        val now = ++keyChange
        app.scope.launch {
            val message = change()
            if (now == keyChange) keyAnswer = message
        }
    }

    /** The user is about to enter another. */
    fun forgetKeyMessage() {
        keyAnswer = null
    }

    /** The app came up: a key that was refused may work by now. */
    fun checkKeyAgain() {
        forgetKeyMessage() // it was about a change made before
        app.scope.launch {
            readKey()
            keyCheck.checkAgain()
        }
    }

    private suspend fun showKey() {
        key = withContext(Dispatchers.IO) { app.vault.read()?.let(ApiKeyFormat::masked) }
    }

    private suspend fun readKey() {
        showKey()
        if (!keyCheck.isChecking) keyCheck.read(hasKey = key != null)
    }

    // History

    /** Removes old dictations and finishes those that were interrupted. Once each time the app comes up. */
    fun tidyHistory() {
        app.scope.launch {
            val now = System.currentTimeMillis()
            val left = withContext(Dispatchers.IO) {
                ignoringFullStorage { app.history.prune(now) }
                app.history.recoverable(now)
            }
            readHistory()
            for (record in left) retry(record.id)
        }
    }

    suspend fun retry(id: String) {
        if (id in retrying) return
        retrying += id
        try {
            withContext(Dispatchers.IO) { DictationPipeline(app.client, app.history, app.settings.load()).process(id) }
        } finally {
            retrying -= id
        }
        readHistory()
    }

    fun startRetrying(id: String) {
        app.scope.launch { retry(id) }
    }

    fun delete(id: String) = changeHistory { app.history.delete(id) }

    fun clearHistory() = changeHistory { app.history.clear() }

    private fun changeHistory(change: () -> Unit) {
        app.scope.launch {
            withContext(Dispatchers.IO) { ignoringFullStorage(change) }
            readHistory()
        }
    }

    /** Now, and whenever something is said, until it is cancelled. The app doesn't lose the focus for that, so nothing else tells. */
    suspend fun followHistory() {
        HistoryStore.changes.collect { readHistory() }
    }

    private suspend fun readHistory() {
        history = withContext(Dispatchers.IO) { app.history.all() }
    }

    private inline fun ignoringFullStorage(save: () -> Unit) {
        try {
            save()
        } catch (_: IOException) {
            // It stays as it was.
        }
    }
}
