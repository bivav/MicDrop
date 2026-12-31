package com.bivav.micdrop.app

import androidx.activity.compose.LocalActivity
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.collapse
import androidx.compose.ui.semantics.expand
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.SpokenNames
import com.bivav.micdrop.core.WritingLanguage
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings

/** What the settings page does besides changing a setting. */
class SettingsActs(
    val enterKey: () -> Unit, val deleteKey: () -> Unit, val clearHistory: () -> Unit, val clearLearned: () -> Unit,
    val suggestContacts: (Boolean) -> Unit = {},
)

private enum class Kept(val title: String, val question: String) {
    HISTORY(Strings.Settings.clearHistory, Strings.History.clearQuestion),
    WORDS(Strings.Settings.clearLearned, Strings.Settings.clearLearnedQuestion),
}

/** One page. Everything is changed right where it is. [showsNames] is for pictures. */
@Composable
fun SettingsScreen(
    settings: AppSettings, change: ((AppSettings) -> AppSettings) -> Unit, setup: AppModel.Setup, version: String, acts: SettingsActs,
    contacts: AppModel.Contacts = AppModel.Contacts(), showsNames: Boolean = false,
) {
    var clearing by rememberSaveable { mutableStateOf<Kept?>(null) }
    CardScreen(Strings.Settings.title) {
        item { Key(setup, acts) }
        item {
            Card(note = Strings.Settings.rawHint) {
                MenuRow(Strings.Settings.writesIn, settings.writesIn?.title ?: Strings.Settings.spokenLanguage) { close ->
                    for (language in listOf(null) + WritingLanguage.entries) {
                        val isChosen = language == settings.writesIn
                        MenuItem(language?.title ?: Strings.Settings.spokenLanguage, if (isChosen) LineIcon.CHECK else null, Modifier.semantics { selected = isChosen }) {
                            close()
                            change { it.copy(writesIn = language) }
                        }
                        if (language == null) Line()
                    }
                }
                Line()
                MenuRow(Strings.Settings.longest, nameOf(settings.maxRecordingSeconds)) { close ->
                    for (length in AppSettings.recordingLengths) {
                        val isChosen = length == settings.maxRecordingSeconds
                        MenuItem(nameOf(length), if (isChosen) LineIcon.CHECK else null, modifier = Modifier.semantics { selected = isChosen }) {
                            close()
                            change { it.copy(maxRecordingSeconds = length) }
                        }
                    }
                }
            }
        }
        item {
            Card(note = Strings.Settings.liveRawHint) {
                SwitchRow(Strings.Settings.liveRawSwitch, settings.typesRawLive, isEnabled = settings.writesIn == null) { isOn -> change { it.copy(typesRawLive = isOn) } }
            }
        }
        item { Card(note = Strings.Settings.ownWordsHint) { OwnWords(settings, change) } }
        item { Card(note = Strings.Settings.namesHint) { Names(settings.names, showsNames) { names -> change { it.copy(names = names(it.names)) } } } }
        item {
            Card(note = Strings.Settings.swipeHint) {
                SwitchRow(Strings.Settings.swipeSwitch, settings.swipeTyping) { isOn -> change { it.copy(swipeTyping = isOn) } }
            }
        }
        item {
            Card(note = if (contacts.isBlocked) Strings.Settings.contactsBlockedHint else Strings.Settings.contactsHint) {
                SwitchRow(Strings.Settings.contactsSwitch, contacts.isOn, turn = acts.suggestContacts)
            }
        }
        item {
            Card(note = Strings.Settings.historyHint) {
                SwitchRow(Strings.History.keep, settings.keepsHistory) { isOn -> change { it.copy(keepsHistory = isOn) } }
            }
        }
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
                MenuItem(Strings.KeyEntry.replace, LineIcon.REFRESH_CW) {
                    close()
                    acts.enterKey()
                }
                MenuItem(Strings.KeyEntry.delete, LineIcon.TRASH_2, isDestructive = true) {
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

/** The names it should spell right, in rows that open below this one. The newest is on top, right below the field. */
@Composable
private fun Names(names: List<String>, isOpenAtFirst: Boolean, change: ((List<String>) -> List<String>) -> Unit) {
    var isOpen by rememberSaveable { mutableStateOf(isOpenAtFirst) }
    val swiped = remember { mutableStateOf<String?>(null) }
    Column(Modifier.animateContentSize()) {
        Row(
            Modifier.fillMaxWidth().clickable(role = Role.Button) { isOpen = !isOpen }
                .semantics { if (isOpen) collapse { isOpen = false; true } else expand { isOpen = true; true } }
                .heightIn(min = 50.dp).padding(start = 16.dp, end = 12.dp),
            Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
        ) {
            Text(Strings.Settings.names, Modifier.weight(1f))
            if (names.isNotEmpty()) Text("${names.size}", color = Design.Color.secondaryText.shown)
            Symbol(LineIcon.CHEVRON_DOWN, Design.Color.secondaryText.shown, Design.Size.iconSmall.dp, turned = if (isOpen) 180f else 0f)
        }
        if (!isOpen) return@Column
        Line()
        NameField { typed ->
            change { SpokenNames.adding(typed, it) }
            SpokenNames.left(typed, SpokenNames.adding(typed, names))
        }
        for (name in names) key(name) {
            Line()
            Swiped(name, swiped, listOf(Act(Strings.Settings.deleteName, LineIcon.TRASH_2, isDestructive = true) { change { all -> all - name } }), tap = null) { Text(name) }
        }
    }
}

/**
 * The field for a new name. It stays open after Done, for the next one. Whoever leaves it added what is in it. [add] answers with
 * what there is no room for: that stays in the field.
 */
@Composable
private fun NameField(add: (String) -> String) {
    val focus = LocalFocusManager.current
    val activity = LocalActivity.current
    var typed by rememberSaveable { mutableStateOf("") }
    val take by rememberUpdatedState { typed = add(typed) }
    var isWriting by remember { mutableStateOf(false) }
    // Another page takes this one's place without the field losing the focus first.
    DisposableEffect(Unit) { onDispose { if (typed.isNotBlank() && activity?.isChangingConfigurations != true) take() } }
    Field(
        typed, { typed = it.replace(Regex("[\\r\\n]+"), ", ") }, hint = Strings.Settings.nameField, name = Strings.Settings.nameField,
        Modifier.onFocusChanged {
            if (isWriting && !it.isFocused) take()
            isWriting = it.isFocused
        },
        isOneLine = true,
        KeyboardOptions(KeyboardCapitalization.Words, autoCorrectEnabled = false, imeAction = ImeAction.Done),
        KeyboardActions(onDone = { if (typed.isBlank()) focus.clearFocus() else take() }),
    )
}
