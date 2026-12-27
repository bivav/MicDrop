package com.bivav.micdrop.app

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.icu.text.DateFormat
import android.icu.text.DisplayContext
import android.os.Build
import android.os.PersistableBundle
import androidx.annotation.DrawableRes
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.collapse
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.expand
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bivav.micdrop.R
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import java.time.Instant
import java.time.ZoneId
import java.util.Date
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** [isKept]: what is said is kept, and [keep] turns that on or off. A tap opens one where it is, and a swipe to the left shows what can be done with it. [opened] and [startsWithNotes] are for pictures. */
@Composable
fun HistoryScreen(
    records: List<DictationRecord>, isKept: Boolean, keep: (Boolean) -> Unit, acts: HistoryActs, opened: String? = null, startsWithNotes: Boolean = false,
) {
    var showsNotes by rememberSaveable { mutableStateOf(startsWithNotes) }
    var asksToClear by rememberSaveable { mutableStateOf(false) }
    var searched by rememberSaveable { mutableStateOf("") }
    var open by rememberSaveable { mutableStateOf(opened) }
    val swiped = remember { mutableStateOf<String?>(null) }
    val menu = @Composable { HistoryMenu(isKept, keep, canClear = records.isNotEmpty()) { asksToClear = true } }
    if (records.isEmpty()) {
        CardScreen(Strings.History.title, menu) {
            item {
                Column(Modifier.fillParentMaxSize(), Arrangement.spacedBy(14.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
                    Symbol(if (isKept) R.drawable.ic_waveform else R.drawable.ic_recent, Design.Color.secondaryText.shown, 52.dp)
                    Text(if (isKept) Strings.History.empty else Strings.History.off, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                    Text(if (isKept) Strings.History.emptyHint else Strings.History.offHint, color = Design.Color.secondaryText.shown, textAlign = TextAlign.Center)
                    if (!isKept) Button({ keep(true) }) { Text(Strings.History.turnOn) }
                }
            }
        }
        return
    }
    val words = searched.trim()
    val hasNotes = records.any { it.isVoiceNote }
    val isOnNotes = showsNotes && hasNotes
    val listed = records.filter { it.isVoiceNote == isOnNotes } // someone else's words are apart from what was said here
    val found = if (words.isEmpty()) listed else listed.filter { record ->
        listOfNotNull(record.cleaned, record.raw).any { it.contains(words, ignoreCase = true) }
    }
    val days = found.groupBy { Instant.ofEpochMilli(it.createdAt).atZone(ZoneId.systemDefault()).toLocalDate() }
    CardScreen(Strings.History.title, menu) {
        if (!isKept) item { Card(note = Strings.History.offNote) { SwitchRow(Strings.History.keep, false, keep) } }
        if (hasNotes) item {
            Choice(Strings.History.title, listOf(false, true), isOnNotes, { if (it) Strings.VoiceNote.several else Strings.VoiceNote.dictations }) { showsNotes = it }
        }
        val search = if (isOnNotes) Strings.VoiceNote.search else Strings.History.search
        item { Card { Field(searched, { searched = it }, hint = search, name = search, isOneLine = true) } }
        if (found.isEmpty()) item {
            Text(if (listed.isEmpty()) Strings.History.empty else Strings.History.notFound(words), Modifier.fillMaxWidth().padding(top = 40.dp), color = Design.Color.secondaryText.shown, textAlign = TextAlign.Center)
        }
        for ((day, those) in days) item(key = day.toString()) {
            Card {
                those.forEachIndexed { i, record ->
                    key(record.id) {
                        if (i > 0) Line()
                        Dictation(record, isOpen = open == record.id, swiped, acts) { open = if (open == record.id) null else record.id }
                    }
                }
            }
        }
    }
    if (asksToClear) Question(Strings.History.clearQuestion, Strings.Settings.clear, {
        searched = ""
        acts.clear()
    }) { asksToClear = false }
}

/** What can be done with what was said. [retrying] are being tried again right now. */
class HistoryActs(val retrying: Set<String>, val retry: (String) -> Unit, val delete: (String) -> Unit, val clear: () -> Unit)

/** The three dots of the page. */
@Composable
private fun HistoryMenu(isKept: Boolean, keep: (Boolean) -> Unit, canClear: Boolean, clear: () -> Unit) = Box {
    var isOpen by remember { mutableStateOf(false) }
    IconButton({ isOpen = true }) { Icon(painterResource(R.drawable.ic_more), contentDescription = Strings.History.more, Modifier.size(22.dp)) }
    Dropdown(isOpen, { isOpen = false }) {
        MenuItem(Strings.History.keep, if (isKept) R.drawable.ic_check else R.drawable.ic_recent,
            modifier = Modifier.semantics { toggleableState = ToggleableState(isKept) }) {
            isOpen = false
            keep(!isKept)
        }
        Line()
        MenuItem(Strings.Settings.clearHistory, R.drawable.ic_bin, isEnabled = canClear, isDestructive = true) {
            isOpen = false
            clear()
        }
    }
}

/** One dictation. Open, it shows all of it, and what was heard. */
@Composable
private fun Dictation(record: DictationRecord, isOpen: Boolean, swiped: MutableState<String?>, acts: HistoryActs, toggle: () -> Unit) {
    val context = LocalContext.current
    val format = remember {
        DateFormat.getDateTimeInstance(DateFormat.RELATIVE_LONG, DateFormat.SHORT).apply { setContext(DisplayContext.CAPITALIZATION_FOR_STANDALONE) }
    }
    var copied by remember { mutableIntStateOf(0) }
    var showsCopied by remember { mutableStateOf(false) }
    LaunchedEffect(copied) {
        if (copied == 0) return@LaunchedEffect
        showsCopied = true
        delay(COPIED_MILLIS)
        showsCopied = false
    }
    fun copying(text: String) = Act(Strings.History.copy, R.drawable.ic_copy) {
        copy(context, text)
        copied++
    }
    val text = textOf(record)
    val all = listOfNotNull(
        text?.let(::copying),
        text?.let { Act(Strings.History.share, R.drawable.ic_share) { share(context, it) } },
        Act(Strings.History.deleteSwipe, R.drawable.ic_bin, isDestructive = true) { acts.delete(record.id) },
    )
    Column(Modifier.animateContentSize()) {
        Swiped(record.id, swiped, all, toggle, isOpen) {
            Text(text ?: whyNone(record), maxLines = if (isOpen) Int.MAX_VALUE else 2, overflow = TextOverflow.Ellipsis,
                color = if (text == null) Design.Color.secondaryText.shown else Design.Color.text.shown)
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                if (showsCopied) {
                    Symbol(R.drawable.ic_check, Design.Color.text.shown, 14.dp)
                    Note(Strings.History.copied, color = Design.Color.text.shown)
                } else {
                    // Today, yesterday, or the date, in the phone's language.
                    val date = format.format(Date(record.createdAt))
                    Note(Strings.History.row(date, record.seconds.roundToInt()))
                }
            }
            if (isOpen && text != null) record.lastError?.let { Note(it, color = MaterialTheme.colorScheme.error) }
        }
        if (!isOpen) return@Column
        // A voice note is only there as it was said.
        val heard = record.raw?.takeIf { !record.isVoiceNote && it.isNotEmpty() && it != text }
        if (heard != null) {
            Line()
            Swiped(record.id + " heard", swiped, listOf(copying(heard)), tap = null) {
                Note(Strings.History.youSaid)
                Text(heard)
            }
        }
        if (record.isVoiceNote && text != null) {
            Line()
            ButtonRow(Strings.History.copy) { copying(text).act() }
        }
        if (record.status in canBeTriedAgain) {
            Line()
            // The keyboard may be working on it right now.
            val isBusy = record.id in acts.retrying || record.isLeased(System.currentTimeMillis())
            ButtonRow(if (isBusy) Strings.History.retrying else Strings.History.retry, !isBusy) { acts.retry(record.id) }
        }
    }
}

private const val COPIED_MILLIS = 1600L
private val canBeTriedAgain = setOf(DictationRecord.Status.TRANSCRIBE_FAILED, DictationRecord.Status.PENDING, DictationRecord.Status.RAW_ONLY)

/** What was typed, or else what was heard. */
private fun textOf(record: DictationRecord): String? = record.cleaned?.ifEmpty { null } ?: record.raw?.ifEmpty { null }

private fun whyNone(record: DictationRecord): String = when (record.status) {
    DictationRecord.Status.RECORDING -> Strings.History.recording
    DictationRecord.Status.PENDING -> if (record.isVoiceNote) Strings.History.writing else Strings.History.pending
    DictationRecord.Status.TRANSCRIBE_FAILED -> record.lastError?.let(Strings.History::failedWhy) ?: Strings.History.failed
    DictationRecord.Status.RAW_ONLY, DictationRecord.Status.DONE -> Strings.History.noText
    DictationRecord.Status.EMPTY -> Strings.History.nothingHeard
}

private class Act(val name: String, @param:DrawableRes val icon: Int, val isDestructive: Boolean = false, val act: () -> Unit)

/** A row with [acts] behind it on the right, as round pictures. Holding it shows them with words. Only one row is swiped at a time. */
@Composable
private fun Swiped(id: String, swiped: MutableState<String?>, acts: List<Act>, tap: (() -> Unit)?, isOpen: Boolean = false, content: @Composable ColumnScope.() -> Unit) {
    val scope = rememberCoroutineScope()
    val moved = remember { Animatable(0f) }
    val room = with(LocalDensity.current) { (ACT * acts.size + ACT_GAP * (acts.size + 1)).toPx() }
    var isHeld by remember { mutableStateOf(false) }
    val isSwiped = swiped.value == id
    LaunchedEffect(isSwiped) { if (!isSwiped) moved.animateTo(0f) }
    // Scrolled away or not found any more, it comes back closed.
    DisposableEffect(id) { onDispose { if (swiped.value == id) swiped.value = null } }
    Box(Modifier.fillMaxWidth().clipToBounds()) {
        if (moved.value < 0f) {
            Row(Modifier.align(Alignment.CenterEnd).padding(horizontal = ACT_GAP), Arrangement.spacedBy(ACT_GAP)) {
                for (each in acts) {
                    val fill = if (each.isDestructive) MaterialTheme.colorScheme.error else Design.Color.accent.shown
                    Box(
                        Modifier.size(ACT).clip(CircleShape).background(fill).clickable(role = Role.Button) {
                            swiped.value = null
                            each.act()
                        }.semantics { contentDescription = each.name },
                        Alignment.Center,
                    ) { Symbol(each.icon, if (each.isDestructive) MaterialTheme.colorScheme.onError else Design.Color.onAccent.shown, 20.dp) }
                }
            }
        }
        CardRow(
            Modifier.offset { IntOffset(moved.value.roundToInt(), 0) }.background(Design.Color.card.shown)
                .draggable(
                    rememberDraggableState { by -> scope.launch { moved.snapTo((moved.value + by).coerceIn(-room, 0f)) } }, Orientation.Horizontal,
                    onDragStopped = { speed ->
                        val stays = moved.value + speed * 0.1f < -room / 2
                        if (stays) swiped.value = id else if (isSwiped) swiped.value = null
                        moved.animateTo(if (stays) -room else 0f)
                    },
                )
                .semantics {
                    // TalkBack says whether it is open.
                    if (tap != null && isOpen) collapse { tap(); true } else if (tap != null) expand { tap(); true }
                }
                .combinedClickable(role = Role.Button, onLongClickLabel = Strings.History.more, onLongClick = { isHeld = true }) {
                    if (isSwiped) swiped.value = null else tap?.invoke()
                },
            content,
        )
        Dropdown(isHeld, { isHeld = false }) {
            for (each in acts) MenuItem(each.name, each.icon, isDestructive = each.isDestructive) {
                isHeld = false
                each.act()
            }
        }
    }
}

private val ACT = 44.dp
private val ACT_GAP = 8.dp

/** Marked as private, so that Android doesn't show it as it copies. */
private fun copy(context: Context, text: String) {
    val clip = ClipData.newPlainText(Strings.App.name, text)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        clip.description.extras = PersistableBundle().apply { putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true) }
    }
    context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
}

/** Android shows where it can go. */
private fun share(context: Context, text: String) {
    val message = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
    context.startActivity(Intent.createChooser(message, null))
}
