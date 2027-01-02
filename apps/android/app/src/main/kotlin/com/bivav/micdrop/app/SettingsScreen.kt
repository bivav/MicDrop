package com.bivav.micdrop.app

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.collapse
import androidx.compose.ui.semantics.expand
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.WritingLanguage
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings

/** What the settings page does besides changing a setting. */
class SettingsActs(
    val enterKey: () -> Unit, val deleteKey: () -> Unit, val clearHistory: () -> Unit, val openDictionary: () -> Unit,
    val suggestContacts: (Boolean) -> Unit = {},
)

/** One page. Everything is changed right where it is, except for the Dictionary, which has a page of its own. [showsAdvanced] is for pictures. */
@Composable
fun SettingsScreen(
    settings: AppSettings, change: ((AppSettings) -> AppSettings) -> Unit, setup: AppModel.Setup, version: String, acts: SettingsActs,
    contacts: AppModel.Contacts = AppModel.Contacts(), showsAdvanced: Boolean = false,
) {
    var hasAdvancedOpen by rememberSaveable { mutableStateOf(showsAdvanced) }
    var asksToClear by rememberSaveable { mutableStateOf(false) }
    CardScreen(Strings.Settings.title) {
        item { Key(setup, acts) }
        item {
            Card(note = Strings.Settings.speakingHint) {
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
                SwitchRow(Strings.Settings.liveRawSwitch, settings.typesRawLive, isEnabled = settings.writesIn == null) { isOn -> change { it.copy(typesRawLive = isOn) } }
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
                Line()
                OwnWords(settings, change)
                Line()
                DictionaryRow(settings.names.size, acts.openDictionary)
            }
        }
        item {
            Card(note = Strings.Settings.opensOnHint) {
                val chosen = if (settings.opensOnMic) Strings.Settings.opensOnMic else Strings.Settings.opensOnKeys
                MenuRow(Strings.Settings.opensOn, chosen) { close ->
                    for (onMic in listOf(true, false)) {
                        val isChosen = onMic == settings.opensOnMic
                        MenuItem(if (onMic) Strings.Settings.opensOnMic else Strings.Settings.opensOnKeys, if (isChosen) LineIcon.CHECK else null,
                            Modifier.semantics { selected = isChosen }) {
                            close()
                            change { it.copy(opensOnMic = onMic) }
                        }
                    }
                }
            }
        }
        item {
            Card(note = if (contacts.isBlocked) Strings.Settings.contactsBlockedHint else Strings.Settings.keepingHint) {
                SwitchRow(Strings.Settings.swipeSwitch, settings.swipeTyping) { isOn -> change { it.copy(swipeTyping = isOn) } }
                Line()
                SwitchRow(Strings.Settings.contactsSwitch, contacts.isOn, turn = acts.suggestContacts)
                Line()
                SwitchRow(Strings.History.keep, settings.keepsHistory) { isOn -> change { it.copy(keepsHistory = isOn) } }
            }
        }
        item {
            Card(note = if (hasAdvancedOpen) Strings.Settings.withoutKeysHint else null) {
                Opening(Strings.Settings.advanced, hasAdvancedOpen, { hasAdvancedOpen = it }) {
                    Line()
                    SwitchRow(Strings.Settings.withoutKeysSwitch, settings.withoutKeys) { isOn -> change { it.copy(withoutKeys = isOn) } }
                }
            }
        }
        item {
            Card(note = Strings.Settings.bottom(version)) {
                ButtonRow(Strings.Settings.clearHistory, isDestructive = true) { asksToClear = true }
            }
        }
    }
    if (asksToClear) Question(Strings.History.clearQuestion, Strings.Settings.clear, acts.clearHistory) { asksToClear = false }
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

/** The user's own words for how Polish writes, below what they are for: that stays clear once something is written. */
@Composable
private fun OwnWords(settings: AppSettings, change: ((AppSettings) -> AppSettings) -> Unit) {
    // Its own copy: what is typed must not wait for the file.
    var words by rememberSaveable(settings.customPrompt.isEmpty()) { mutableStateOf(settings.customPrompt) }
    Field(words, { new ->
        words = new
        change { it.copy(customPrompt = new) }
    }, hint = Strings.Settings.ownWordsHint, name = Strings.Settings.ownWords, title = Strings.Settings.ownWords)
}

/** How many there are, and the way to them. */
@Composable
private fun DictionaryRow(count: Int, open: () -> Unit) = Row(
    Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = open).heightIn(min = 50.dp).padding(start = 16.dp, end = 12.dp),
    Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
) {
    Text(Strings.Dictionary.title, Modifier.weight(1f))
    if (count > 0) Text("$count", color = Design.Color.secondaryText.shown)
    Symbol(LineIcon.CHEVRON_RIGHT, Design.Color.secondaryText.shown, Design.Size.iconSmall.dp)
}

/** A row that opens others below it. */
@Composable
private fun Opening(title: String, isOpen: Boolean, open: (Boolean) -> Unit, rows: @Composable () -> Unit) = Column(Modifier.animateContentSize()) {
    Row(
        Modifier.fillMaxWidth().clickable(role = Role.Button) { open(!isOpen) }
            .semantics { if (isOpen) collapse { open(false); true } else expand { open(true); true } }
            .heightIn(min = 50.dp).padding(start = 16.dp, end = 12.dp),
        Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
    ) {
        Text(title, Modifier.weight(1f))
        Symbol(LineIcon.CHEVRON_DOWN, Design.Color.secondaryText.shown, Design.Size.iconSmall.dp, turned = if (isOpen) 180f else 0f)
    }
    if (isOpen) rows()
}
