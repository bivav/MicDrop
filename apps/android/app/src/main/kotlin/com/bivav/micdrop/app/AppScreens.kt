package com.bivav.micdrop.app

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.PersistableBundle
import android.view.WindowManager
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicSecureTextField
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bivav.micdrop.R
import com.bivav.micdrop.core.AppSettings
import com.bivav.micdrop.core.CleanupLevel
import com.bivav.micdrop.core.ClipList
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.HistoryStore
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import java.text.DateFormat
import java.util.Date
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

private enum class Tab(val title: String, @param:DrawableRes val icon: Int) {
    SETUP(Strings.Setup.title, R.drawable.ic_setup),
    HISTORY(Strings.History.title, R.drawable.ic_recent),
    SETTINGS(Strings.Settings.title, R.drawable.ic_settings),
}

@Composable
fun AppScreens(model: AppModel, phone: PhoneSettings) {
    var tab by rememberSaveable { mutableStateOf(Tab.SETUP) }
    var entersKey by rememberSaveable { mutableStateOf(false) }
    var dictation by rememberSaveable { mutableStateOf<String?>(null) }
    BackHandler(entersKey || dictation != null) {
        entersKey = false
        dictation = null
    }
    Scaffold(
        bottomBar = {
            NavigationBar(containerColor = Design.Color.card.shown, tonalElevation = 0.dp) {
                for (each in Tab.entries) {
                    NavigationBarItem(
                        selected = tab == each,
                        onClick = {
                            tab = each
                            entersKey = false
                            dictation = null
                        },
                        icon = { Symbol(each.icon, androidx.compose.material3.LocalContentColor.current) },
                        label = { Text(each.title) },
                        colors = NavigationBarItemDefaults.colors(
                            selectedIconColor = Design.Color.text.shown, selectedTextColor = Design.Color.text.shown,
                            unselectedIconColor = Design.Color.secondaryText.shown, unselectedTextColor = Design.Color.secondaryText.shown,
                            indicatorColor = Design.Color.accent.shown.copy(alpha = Design.Opacity.pill),
                        ),
                    )
                }
            }
        },
    ) { inside ->
        val bar = PaddingValues(bottom = inside.calculateBottomPadding())
        Box(Modifier.padding(bar).consumeWindowInsets(bar).imePadding()) {
            val opened = model.history.find { it.id == dictation }
            when {
                entersKey -> KeyScreen(model) { entersKey = false }
                tab == Tab.SETUP -> SetupScreen(model.setup, phone) { entersKey = true }
                tab == Tab.HISTORY && opened != null -> DictationScreen(opened, opened.id in model.retrying, { model.startRetrying(opened.id) }) { dictation = null }
                tab == Tab.HISTORY -> HistoryScreen(model.history, { dictation = it }, model::delete, model::clearHistory)
                else -> SettingsScreen(model.settings, model::change, model.learnedCount, model::clearLearnedWords,
                    ClipboardSettings(model.canClearClipboard, model::keepClipboard, model::clearClipboard)) { entersKey = true }
            }
        }
    }
}

@Composable
fun SetupScreen(setup: AppModel.Setup, phone: PhoneSettings, enterKey: () -> Unit) = CardScreen(Strings.Setup.title) {
    item {
        Card {
            Row(Modifier.padding(16.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                Image(painterResource(R.drawable.logo), contentDescription = null, Modifier.size(60.dp).clip(RoundedCornerShape(14.dp)))
                Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(Strings.App.name, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                    Text(Strings.App.motto, color = Design.Color.secondaryText.shown, fontSize = 15.sp, lineHeight = 20.sp)
                }
            }
        }
    }
    item {
        Card {
            Step(Strings.Setup.addKeyboard, Strings.Setup.addKeyboardHint, setup.isTurnedOn, phone.turnOnKeyboard)
            Line()
            Step(Strings.Setup.chooseKeyboard, Strings.Setup.chooseKeyboardHint, setup.isChosen, phone.chooseKeyboard)
            Line()
            Step(Strings.Setup.microphone, Strings.Setup.microphoneOff.takeIf { setup.isMicrophoneBlocked }, setup.hasMicrophone, phone.allowMicrophone)
            Line()
            Step(Strings.Setup.key, setup.key, setup.key != null, enterKey)
        }
    }
    item {
        Card {
            CardRow { Text(Strings.Setup.privacy) }
            Line()
            CardRow { Text(Strings.Setup.tip, color = Design.Color.secondaryText.shown) }
        }
    }
}

@Composable
private fun Step(title: String, hint: String?, isDone: Boolean, tap: () -> Unit) = Row(
    Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = tap).heightIn(min = 56.dp).padding(horizontal = 16.dp, vertical = 10.dp)
        .semantics { stateDescription = if (isDone) Strings.Setup.stepDone else Strings.Setup.stepToDo },
    Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
) {
    if (isDone) {
        Box(Modifier.size(22.dp).background(Design.Color.accent.shown, CircleShape), Alignment.Center) { Symbol(R.drawable.ic_check, Design.Color.onAccent.shown, 14.dp) }
    } else {
        Box(Modifier.size(22.dp).border(1.8.dp, Design.Color.secondaryText.shown, CircleShape))
    }
    Column {
        Text(title)
        if (hint != null) Note(hint)
    }
}

/** The key is only ever here, encrypted on the phone, and on its way to OpenAI. It can't be captured in a screenshot. */
@Composable
fun KeyScreen(model: AppModel, close: () -> Unit) {
    val window = LocalActivity.current?.window
    DisposableEffect(window) {
        val wasSecure = window != null && window.attributes.flags and WindowManager.LayoutParams.FLAG_SECURE != 0
        window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        onDispose { if (!wasSecure) window?.clearFlags(WindowManager.LayoutParams.FLAG_SECURE) }
    }
    KeyContent(model.setup.key, model::saveKey, model::deleteKey, close)
}

@Composable
fun KeyContent(saved: String?, save: suspend (String) -> AppModel.KeyMessage, delete: suspend () -> AppModel.KeyMessage, close: () -> Unit) {
    // Not rememberSaveable: Android would keep a copy of the key.
    val input = remember { TextFieldState() }
    var isReplacing by remember { mutableStateOf(false) }
    var isBusy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<AppModel.KeyMessage?>(null) }
    val scope = rememberCoroutineScope()
    fun run(work: suspend () -> AppModel.KeyMessage) {
        isBusy = true
        message = null
        scope.launch {
            try {
                message = work()
            } finally {
                isBusy = false
            }
        }
    }
    CardScreen(Strings.KeyEntry.title, back = close) {
        item {
            if (saved != null && !isReplacing) {
                Card(Strings.KeyEntry.saved) {
                    CardRow { Text(saved, fontFamily = FontFamily.Monospace) }
                    Line()
                    ButtonRow(Strings.KeyEntry.replace, !isBusy) {
                        isReplacing = true
                        message = null
                    }
                    Line()
                    ButtonRow(Strings.KeyEntry.delete, !isBusy, isDestructive = true) { run(delete) }
                }
            } else {
                Card(Strings.KeyEntry.field) {
                    BasicSecureTextField(
                        input, Modifier.fillMaxWidth().semantics { contentDescription = Strings.KeyEntry.field },
                        textStyle = TextStyle(color = Design.Color.text.shown, fontSize = 16.sp, fontFamily = FontFamily.Monospace),
                        cursorBrush = SolidColor(Design.Color.accent.shown),
                        decorator = { field ->
                            CardRow {
                                Box {
                                    if (input.text.isEmpty()) Text(Strings.KeyEntry.example, color = Design.Color.secondaryText.shown, fontFamily = FontFamily.Monospace)
                                    field()
                                }
                            }
                        },
                    )
                    Line()
                    ButtonRow(Strings.KeyEntry.save, input.text.isNotEmpty() && !isBusy) {
                        run {
                            save(input.text.toString()).also {
                                if (it.text != Strings.KeyEntry.wrongFormat && it.text != Strings.KeyEntry.cannotSave) {
                                    input.clearText()
                                    isReplacing = false
                                }
                            }
                        }
                    }
                    if (isReplacing) {
                        Line()
                        ButtonRow(Strings.KeyEntry.cancel) {
                            isReplacing = false
                            input.clearText()
                        }
                    }
                }
            }
        }
        message?.let {
            item { Card { CardRow { Text(it.text, color = if (it.isError) MaterialTheme.colorScheme.error else Design.Color.text.shown) } } }
        }
    }
}

@Composable
fun HistoryScreen(records: List<DictationRecord>, open: (String) -> Unit, delete: (String) -> Unit, clear: () -> Unit) {
    var asksToClear by rememberSaveable { mutableStateOf(false) }
    if (records.isEmpty()) {
        CardScreen(Strings.History.title) {
            item {
                Column(Modifier.fillParentMaxSize(), Arrangement.spacedBy(14.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
                    Symbol(R.drawable.ic_recent, Design.Color.secondaryText.shown, 48.dp)
                    Text(Strings.History.empty, fontSize = 20.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }
        return
    }
    CardScreen(Strings.History.title, action = { TextButton({ asksToClear = true }) { Text(Strings.History.clear, fontSize = 16.sp) } }) {
        item {
            Card(note = Strings.History.footer(HistoryStore.MAX_ENTRIES)) {
                records.forEachIndexed { i, record ->
                    if (i > 0) Line()
                    HistoryRow(record, { open(record.id) }) { delete(record.id) }
                }
            }
        }
    }
    if (asksToClear) {
        Question(Strings.History.clearQuestion, Strings.History.clearExplanation, Strings.History.deleteAll, clear) { asksToClear = false }
    }
}

@Composable
private fun HistoryRow(record: DictationRecord, open: () -> Unit, delete: () -> Unit) {
    var offersDelete by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().combinedClickable(role = Role.Button, onLongClickLabel = Strings.History.deleteOne, onLongClick = { offersDelete = true }, onClick = open)
            .padding(start = 16.dp, end = 12.dp, top = 11.dp, bottom = 11.dp),
        Arrangement.spacedBy(10.dp), Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(summary(record), maxLines = 2, overflow = TextOverflow.Ellipsis)
            val date = DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(record.createdAt))
            Note(Strings.History.row(date, record.seconds.roundToInt()))
        }
        Symbol(R.drawable.ic_next, Design.Color.secondaryText.shown.copy(alpha = 0.6f), 15.dp)
        DropdownMenu(offersDelete, { offersDelete = false }, containerColor = Design.Color.card.shown) {
            DropdownMenuItem({ Text(Strings.History.deleteOne, color = MaterialTheme.colorScheme.error) }, {
                offersDelete = false
                delete()
            })
        }
    }
}

private fun summary(record: DictationRecord): String =
    record.cleaned?.ifEmpty { null } ?: record.raw?.ifEmpty { null } ?: when (record.status) {
        DictationRecord.Status.RECORDING -> Strings.History.recording
        DictationRecord.Status.PENDING -> Strings.History.pending
        DictationRecord.Status.TRANSCRIBE_FAILED -> record.lastError?.let(Strings.History::failedWhy) ?: Strings.History.failed
        DictationRecord.Status.RAW_ONLY, DictationRecord.Status.DONE -> Strings.History.noText
        DictationRecord.Status.EMPTY -> Strings.History.nothingHeard
    }

@Composable
fun DictationScreen(record: DictationRecord, isRetrying: Boolean, retry: () -> Unit, close: () -> Unit) = CardScreen(Strings.History.detail, back = close) {
    for ((title, text) in listOf(Strings.History.cleaned to record.cleaned, Strings.History.raw to record.raw)) {
        if (text != null) item { TextCard(title, text) }
    }
    record.lastError?.let { item { Card(Strings.History.error) { CardRow { Text(it) } } } }
    val canRetry = record.status == DictationRecord.Status.TRANSCRIBE_FAILED || record.status == DictationRecord.Status.PENDING ||
        record.status == DictationRecord.Status.RAW_ONLY
    if (canRetry || isRetrying) {
        item {
            Card {
                // The keyboard may be working on it right now.
                val isFree = !isRetrying && !record.isLeased(System.currentTimeMillis())
                ButtonRow(if (isRetrying) Strings.History.retrying else Strings.History.retry, isFree, tap = retry)
            }
        }
    }
}

@Composable
private fun TextCard(title: String, text: String) = Card(title) {
    val context = LocalContext.current
    SelectionContainer { CardRow { Text(text) } }
    Line()
    ButtonRow(Strings.History.copy) { copy(context, text) }
}

/** Marked as private, so that Android doesn't show it as it copies. */
private fun copy(context: Context, text: String) {
    val clip = ClipData.newPlainText(Strings.App.name, text)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        clip.description.extras = PersistableBundle().apply { putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true) }
    }
    context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
}

/** [keep] turns it on or off, [clear] leaves the favourites. */
class ClipboardSettings(val canClear: Boolean, val keep: (Boolean) -> Unit, val clear: () -> Unit)

@Composable
fun SettingsScreen(
    settings: AppSettings, change: ((AppSettings) -> AppSettings) -> Unit, learnedCount: Int, clearLearned: () -> Unit,
    clipboard: ClipboardSettings, manageKey: () -> Unit,
) {
    var asksToClear by rememberSaveable { mutableStateOf(false) }
    var asksToClearClipboard by rememberSaveable { mutableStateOf(false) }
    CardScreen(Strings.Settings.title) {
        item { CleanupCard(settings, change) }
        item {
            Card(Strings.Settings.maxLength) {
                Row(Modifier.fillMaxWidth().padding(10.dp).clip(RoundedCornerShape(12.dp)).background(Design.Color.background.shown).padding(3.dp)) {
                    for (length in AppSettings.recordingLengths) {
                        val isSelected = settings.maxRecordingSeconds == length
                        Box(
                            Modifier.weight(1f).clip(RoundedCornerShape(10.dp)).background(if (isSelected) Design.Color.accent.shown else Color.Transparent)
                                .selectable(isSelected, role = Role.RadioButton) { change { it.copy(maxRecordingSeconds = length) } }.heightIn(min = 42.dp),
                            Alignment.Center,
                        ) {
                            Text(Strings.Settings.seconds(length), color = if (isSelected) Design.Color.onAccent.shown else Design.Color.text.shown,
                                fontSize = 14.sp, fontWeight = FontWeight.Medium)
                        }
                    }
                }
            }
        }
        item {
            Card(Strings.Settings.swipe) {
                SwitchRow(Strings.Settings.swipeSwitch, Strings.Settings.swipeHint, settings.swipeTyping) { isOn -> change { it.copy(swipeTyping = isOn) } }
            }
        }
        item {
            Card(Strings.Settings.clipboard) {
                SwitchRow(Strings.Settings.clipboardSwitch, Strings.Settings.clipboardHint(ClipList.MAX_RECENT), settings.keepsClipboard, clipboard.keep)
                Line()
                ButtonRow(Strings.Settings.clearClipboard, clipboard.canClear, isDestructive = true) { asksToClearClipboard = true }
            }
        }
        item {
            Card(Strings.Settings.suggestions) {
                CardRow {
                    Text(if (learnedCount == 1) Strings.Settings.oneWordLearned else Strings.Settings.wordsLearned(learnedCount))
                    Note(Strings.Settings.learnedHint)
                }
                Line()
                ButtonRow(Strings.Settings.clearLearned, learnedCount > 0, isDestructive = true) { asksToClear = true }
            }
        }
        item { Card(Strings.Settings.key) { OpenRow(Strings.Settings.manageKey, tap = manageKey) } }
    }
    if (asksToClear) Question(Strings.Settings.clearLearnedQuestion, null, Strings.Settings.clearLearned, clearLearned) { asksToClear = false }
    if (asksToClearClipboard) {
        Question(Strings.Clipboard.clearQuestion, null, Strings.Clipboard.clear, clipboard.clear) { asksToClearClipboard = false }
    }
}

/** A switch with what it does below its name. */
@Composable
private fun SwitchRow(title: String, hint: String, isOn: Boolean, turn: (Boolean) -> Unit) = Row(
    Modifier.toggleable(isOn, role = Role.Switch, onValueChange = turn).padding(horizontal = 16.dp, vertical = 12.dp),
    Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
) {
    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
        Text(title)
        Note(hint)
    }
    Switch(isOn, onCheckedChange = null, colors = SwitchDefaults.colors(
        checkedTrackColor = Design.Color.switchOn.shown, checkedThumbColor = Color.White, checkedBorderColor = Color.Transparent,
    ))
}

@Composable
private fun CleanupCard(settings: AppSettings, change: ((AppSettings) -> AppSettings) -> Unit) = Card(Strings.Settings.cleanup) {
    val levels = CleanupLevel.entries
    CardRow {
        Slider(
            value = settings.cleanupLevel.ordinal.toFloat(),
            onValueChange = { value -> change { it.copy(cleanupLevel = levels[value.roundToInt().coerceIn(levels.indices)]) } },
            Modifier.alpha(if (settings.hasCustomPrompt) 0.4f else 1f).semantics {
                contentDescription = Strings.Settings.cleanup
                stateDescription = settings.cleanupLevel.title
            },
            valueRange = 0f..levels.lastIndex.toFloat(), steps = levels.size - 2,
            colors = SliderDefaults.colors(inactiveTrackColor = Design.Color.secondaryText.shown.copy(alpha = Design.Opacity.divider)),
        )
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
            for (level in levels) {
                val isSelected = level == settings.cleanupLevel
                Text(level.title, color = if (isSelected) Design.Color.text.shown else Design.Color.secondaryText.shown, fontSize = 13.sp,
                    fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal)
            }
        }
        Note(settings.cleanupLevel.summary)
        if (settings.hasCustomPrompt) Note(Strings.Settings.customIsOn)
        Note(Strings.Settings.rawHint)
    }
    Line()
    var isOpen by rememberSaveable { mutableStateOf(false) }
    OpenRow(Strings.Settings.customPrompt, isOpen) { isOpen = !isOpen }
    if (isOpen) {
        // Its own copy: what is typed must not wait for the file.
        var prompt by rememberSaveable { mutableStateOf(settings.customPrompt) }
        BasicTextField(
            prompt,
            {
                prompt = it
                change { old -> old.copy(customPrompt = it) }
            },
            Modifier.fillMaxWidth().heightIn(min = 200.dp).padding(horizontal = 16.dp).semantics { contentDescription = Strings.Settings.customPrompt },
            textStyle = TextStyle(color = Design.Color.text.shown, fontSize = 16.sp, lineHeight = 22.sp),
            cursorBrush = SolidColor(Design.Color.accent.shown),
        )
        CardRow { Note(Strings.Settings.customPromptHint) }
        Line()
        ButtonRow(Strings.Settings.clear, prompt.isNotEmpty()) {
            prompt = ""
            change { it.copy(customPrompt = "") }
        }
    }
}

@Composable
private fun Question(title: String, explanation: String?, yes: String, act: () -> Unit, close: () -> Unit) = AlertDialog(
    onDismissRequest = close,
    title = { Text(title, fontSize = 19.sp, fontWeight = FontWeight.SemiBold) },
    text = explanation?.let { { Text(it) } },
    confirmButton = {
        TextButton({
            close()
            act()
        }) { Text(yes, color = MaterialTheme.colorScheme.error) }
    },
    dismissButton = { TextButton(close) { Text(Strings.KeyEntry.cancel) } },
    containerColor = Design.Color.card.shown,
)
