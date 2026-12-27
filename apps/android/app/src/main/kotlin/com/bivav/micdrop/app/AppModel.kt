package com.bivav.micdrop.app

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.provider.Settings
import android.view.inputmethod.InputMethodManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.bivav.micdrop.MicDropApplication
import com.bivav.micdrop.core.ApiKeyFormat
import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.DictationError
import com.bivav.micdrop.core.DictationPipeline
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.keyboard.Copies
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
    ) {
        val isDone: Boolean get() = isTurnedOn && isChosen && hasMicrophone && key != null
    }

    var setup by mutableStateOf(Setup())
        private set
    var settings by mutableStateOf(AppSettings())
        private set
    var history by mutableStateOf(emptyList<DictationRecord>())
        private set
    var learnedCount by mutableIntStateOf(0)
        private set

    /** Dictations that are being tried again here. */
    var retrying by mutableStateOf(emptySet<String>())
        private set

    /** Something copied is kept that isn't a favourite. */
    var canClearClipboard by mutableStateOf(false)
        private set
    private var askedForMicrophone = false
    private val copies by lazy { Copies(app.clipboard, app.settings, app.clipStore) }

    /** Saves in the order of the changes, so that an older one never wins. */
    private val oneByOne = Dispatchers.IO.limitedParallelism(1)

    /** The app came up, or something that covered it went away. */
    fun refresh(activity: Activity) {
        val keyboards = app.getSystemService(InputMethodManager::class.java)
        val hasMicrophone = app.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        setup = Setup(
            isTurnedOn = keyboards.enabledInputMethodList.any { it.packageName == app.packageName },
            isChosen = Settings.Secure.getString(app.contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD)
                ?.substringBefore('/') == app.packageName,
            hasMicrophone = hasMicrophone,
            isMicrophoneBlocked = !hasMicrophone && askedForMicrophone &&
                !activity.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO),
            key = setup.key,
        )
        app.scope.launch {
            readKey()
            settings = withContext(oneByOne) { app.settings.load() }
            learnedCount = withContext(Dispatchers.IO) { app.learnedWords.load().count }
            readClipboard()
            readHistory()
        }
    }

    fun microphoneAnswered(activity: Activity) {
        askedForMicrophone = true
        refresh(activity)
    }

    // Settings

    /** The pill on the keyboard changes how it writes, also while the app is open. */
    fun readSettings() {
        app.scope.launch { settings = withContext(oneByOne) { app.settings.load() } }
    }

    fun change(change: (AppSettings) -> AppSettings) {
        settings = change(settings) // at once, so that a slider follows the finger
        app.scope.launch(oneByOne) { ignoringFullStorage { app.settings.update(change) } }
    }

    /** Turned on, it keeps what is on the clipboard now. */
    fun keepClipboard(isOn: Boolean) {
        change { it.copy(keepsClipboard = isOn) }
        app.scope.launch {
            withContext(oneByOne) { copies.look() }
            readClipboard()
        }
    }

    /** All but the favourites. */
    fun clearClipboard() {
        app.scope.launch {
            withContext(oneByOne) { ignoringFullStorage { app.clipStore.change(System.currentTimeMillis()) { it.cleared() } } }
            readClipboard()
        }
    }

    private suspend fun readClipboard() {
        canClearClipboard = withContext(oneByOne) { app.clipStore.list(System.currentTimeMillis()).recent.isNotEmpty() }
    }

    fun clearLearnedWords() {
        app.scope.launch {
            withContext(Dispatchers.IO) { ignoringFullStorage { app.learnedWords.clear() } }
            learnedCount = 0
        }
    }

    // The key

    class KeyMessage(val text: String, val isError: Boolean)

    /** Saves [input] and asks OpenAI whether it works. */
    suspend fun saveKey(input: String): KeyMessage {
        val key = ApiKeyFormat.normalized(input) ?: return KeyMessage(Strings.KeyEntry.wrongFormat, isError = true)
        try {
            withContext(Dispatchers.IO) { app.vault.save(key) }
        } catch (_: IOException) {
            return KeyMessage(Strings.KeyEntry.cannotSave, isError = true)
        }
        readKey()
        return try {
            withContext(Dispatchers.IO) { app.client.validateKey() }
            KeyMessage(Strings.KeyEntry.works, isError = false)
        } catch (error: DictationError) {
            KeyMessage(problem(error), isError = true)
        }
    }

    suspend fun deleteKey(): KeyMessage {
        val message = try {
            withContext(Dispatchers.IO) { app.vault.delete() }
            KeyMessage(Strings.KeyEntry.deleted, isError = false)
        } catch (_: IOException) {
            KeyMessage(Strings.KeyEntry.cannotDelete, isError = true)
        }
        readKey()
        return message
    }

    private suspend fun readKey() {
        val masked = withContext(Dispatchers.IO) { app.vault.read()?.let(ApiKeyFormat::masked) }
        setup = with(setup) { Setup(isTurnedOn, isChosen, hasMicrophone, isMicrophoneBlocked, masked) }
    }

    private fun problem(error: DictationError): String = when (error) {
        DictationError.InvalidKey -> Strings.KeyEntry.rejected
        DictationError.NoCredit -> Strings.KeyEntry.noCredit
        DictationError.SpendLimit -> Strings.KeyEntry.spendLimit
        DictationError.NotAllowed -> Strings.KeyEntry.notAllowed
        DictationError.UnsupportedPlace -> Strings.KeyEntry.unsupportedPlace
        DictationError.Busy -> Strings.KeyEntry.busy
        DictationError.Offline -> Strings.KeyEntry.offline
        else -> Strings.KeyEntry.notChecked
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
