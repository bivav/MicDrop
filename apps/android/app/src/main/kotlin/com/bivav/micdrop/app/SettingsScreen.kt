package com.bivav.micdrop.app

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import com.bivav.micdrop.R
import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.ClipList
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings

/** What the settings page does besides changing a setting. [clearClipboard] leaves the favourites. */
class SettingsActs(
    val enterKey: () -> Unit, val deleteKey: () -> Unit, val keepClipboard: (Boolean) -> Unit,
    val clearHistory: () -> Unit, val clearClipboard: () -> Unit, val clearLearned: () -> Unit,
)

private enum class Kept(val title: String, val question: String) {
    HISTORY(Strings.Settings.clearHistory, Strings.History.clearQuestion),
    CLIPBOARD(Strings.Settings.clearClipboard, Strings.Clipboard.clearQuestion),
    WORDS(Strings.Settings.clearLearned, Strings.Settings.clearLearnedQuestion),
}

/** One page. Everything is changed right where it is. */
@Composable
fun SettingsScreen(settings: AppSettings, change: ((AppSettings) -> AppSettings) -> Unit, setup: AppModel.Setup, version: String, acts: SettingsActs) {
    var clearing by rememberSaveable { mutableStateOf<Kept?>(null) }
    CardScreen(Strings.Settings.title) {
        item { Key(setup, acts) }
        item {
            Card(note = Strings.Settings.rawHint) {
                MenuRow(Strings.Settings.longest, nameOf(settings.maxRecordingSeconds)) { close ->
                    for (length in AppSettings.recordingLengths) {
                        val isChosen = length == settings.maxRecordingSeconds
                        MenuItem(nameOf(length), if (isChosen) R.drawable.ic_check else null, modifier = Modifier.semantics { selected = isChosen }) {
                            close()
                            change { it.copy(maxRecordingSeconds = length) }
                        }
                    }
                }
            }
        }
        item {
            Card(note = Strings.Settings.liveRawHint) {
                SwitchRow(Strings.Settings.liveRawSwitch, settings.typesRawLive) { isOn -> change { it.copy(typesRawLive = isOn) } }
            }
        }
        item {
            Card(note = Strings.Settings.swipeHint) {
                SwitchRow(Strings.Settings.swipeSwitch, settings.swipeTyping) { isOn -> change { it.copy(swipeTyping = isOn) } }
            }
        }
        item {
            Card(note = Strings.Settings.historyHint) {
                SwitchRow(Strings.History.keep, settings.keepsHistory) { isOn -> change { it.copy(keepsHistory = isOn) } }
            }
        }
        item {
            Card(note = Strings.Settings.clipboardHint(ClipList.MAX_RECENT)) {
                SwitchRow(Strings.Settings.clipboardSwitch, settings.keepsClipboard, acts.keepClipboard)
            }
        }
        item { Card(note = Strings.Settings.ownWordsHint) { OwnWords(settings, change) } }
        item {
            Card(note = Strings.Settings.bottom(version)) {
                for (kept in Kept.entries) {
                    if (kept.ordinal > 0) Line()
                    ButtonRow(kept.title, isDestructive = true) { clearing = kept }
                }
            }
        }
    }
    clearing?.let { kept ->
        val clear = when (kept) {
            Kept.HISTORY -> acts.clearHistory
            Kept.CLIPBOARD -> acts.clearClipboard
            Kept.WORDS -> acts.clearLearned
        }
        Question(kept.question, Strings.Settings.clear, clear) { clearing = null }
    }
}

private fun nameOf(seconds: Int) = when {
    seconds < 60 -> Strings.Settings.halfMinute
    seconds == 60 -> Strings.Settings.oneMinute
    else -> Strings.Settings.minutes(seconds / 60)
}

/** Only its last characters are ever shown. */
@Composable
private fun Key(setup: AppModel.Setup, acts: SettingsActs) {
    var asksToDelete by rememberSaveable { mutableStateOf(false) }
    val isWrong = setup.keyMessage?.isError == true && !setup.isCheckingKey
    Card(
        note = if (setup.isCheckingKey) Strings.KeyEntry.checking else setup.keyMessage?.text ?: Strings.Setup.keyText,
        noteColor = if (isWrong) MaterialTheme.colorScheme.error else Design.Color.secondaryText.shown,
    ) {
        if (setup.key == null) {
            ButtonRow(Strings.Setup.addKey, tap = acts.enterKey)
        } else {
            MenuRow(Strings.Settings.key, setup.key, isEnabled = !setup.isCheckingKey) { close ->
                MenuItem(Strings.KeyEntry.replace, R.drawable.ic_redo) {
                    close()
                    acts.enterKey()
                }
                MenuItem(Strings.KeyEntry.delete, R.drawable.ic_bin, isDestructive = true) {
                    close()
                    asksToDelete = true
                }
            }
        }
    }
    if (asksToDelete) Question(Strings.KeyEntry.deleteQuestion, Strings.KeyEntry.delete, acts.deleteKey) { asksToDelete = false }
}

/** The user's own words for how Polish writes. */
@Composable
private fun OwnWords(settings: AppSettings, change: ((AppSettings) -> AppSettings) -> Unit) {
    // Its own copy: what is typed must not wait for the file.
    var words by rememberSaveable(settings.customPrompt.isEmpty()) { mutableStateOf(settings.customPrompt) }
    Field(words, { new ->
        words = new
        change { it.copy(customPrompt = new) }
    }, hint = Strings.Settings.ownWords, name = Strings.Settings.ownWords)
}
