package com.bivav.micdrop.app

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bivav.micdrop.core.DictationRecord
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings
import java.time.Instant
import java.time.ZoneId
import kotlin.math.roundToInt

/** [isKept]: what is said is kept, and [keep] turns that on or off. A tap opens one where it is, and a swipe to the left shows what can be done with it. */
@Composable
fun HistoryScreen(records: List<DictationRecord>, isKept: Boolean, keep: (Boolean) -> Unit, acts: HistoryActs, opened: String? = null) {
    var asksToClear by rememberSaveable { mutableStateOf(false) }
    var searched by rememberSaveable { mutableStateOf("") }
    var open by rememberSaveable { mutableStateOf(opened) }
    val swiped = remember { mutableStateOf<String?>(null) }
    val menu = @Composable { KeptMenu(Strings.History.keep, LineIcon.CLOCK, isKept, keep, Strings.Settings.clearHistory, canClear = records.isNotEmpty()) { asksToClear = true } }
    if (records.isEmpty()) {
        CardScreen(Strings.History.title, menu) {
            item {
                EmptyPage(
                    if (isKept) LineIcon.AUDIO_LINES else LineIcon.CLOCK, if (isKept) Strings.History.empty else Strings.History.off,
                    if (isKept) Strings.History.emptyHint else Strings.History.offHint, Strings.History.turnOn.takeIf { !isKept },
                ) { keep(true) }
            }
        }
        return
    }
    val words = searched.trim()
    val found = if (words.isEmpty()) records else records.filter { record ->
        listOfNotNull(record.cleaned, record.raw).any { it.contains(words, ignoreCase = true) }
    }
    val days = found.groupBy { Instant.ofEpochMilli(it.createdAt).atZone(ZoneId.systemDefault()).toLocalDate() }
    CardScreen(Strings.History.title, menu) {
        if (!isKept) item { Card(note = Strings.History.offNote) { SwitchRow(Strings.History.keep, false, turn = keep) } }
        item { Card { Field(searched, { searched = it }, hint = Strings.History.search, name = Strings.History.search, isOneLine = true) } }
        if (found.isEmpty()) item {
            Text(Strings.History.notFound(words), Modifier.fillMaxWidth().padding(top = 40.dp), color = Design.Color.secondaryText.shown, textAlign = TextAlign.Center)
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

/** One dictation. Open, it shows all of it, and what was heard. */
@Composable
private fun Dictation(record: DictationRecord, isOpen: Boolean, swiped: MutableState<String?>, acts: HistoryActs, toggle: () -> Unit) {
    val context = LocalContext.current
    val copying = rememberCopying()
    fun copying(text: String) = Act(Strings.History.copy, LineIcon.COPY) { copying.copy(text) }
    val text = textOf(record)
    val all = listOfNotNull(
        text?.let(::copying),
        text?.let { Act(Strings.History.share, LineIcon.SHARE) { share(context, it) } },
        Act(Strings.History.deleteSwipe, LineIcon.TRASH_2, isDestructive = true) { acts.delete(record.id) },
    )
    Column(Modifier.animateContentSize()) {
        Swiped(record.id, swiped, all, toggle, isOpen) {
            Text(text ?: whyNone(record), maxLines = if (isOpen) Int.MAX_VALUE else 2, overflow = TextOverflow.Ellipsis,
                color = if (text == null) Design.Color.secondaryText.shown else Design.Color.text.shown)
            CopyNote(copying, Strings.History.row(inWords(record.createdAt), record.seconds.roundToInt()))
            if (isOpen && text != null) record.lastError?.let { Note(it, color = MaterialTheme.colorScheme.error) }
        }
        if (!isOpen) return@Column
        val heard = record.raw?.takeIf { it.isNotEmpty() && it != text }
        if (heard != null) {
            Line()
            Swiped(record.id + " heard", swiped, listOf(copying(heard)), tap = null) {
                Note(Strings.History.youSaid)
                Text(heard)
            }
        }
        if (record.status in canBeTriedAgain) {
            Line()
            // The keyboard may be working on it right now.
            val isBusy = record.id in acts.retrying || record.isLeased(System.currentTimeMillis())
            ButtonRow(if (isBusy) Strings.History.retrying else Strings.History.retry, !isBusy) { acts.retry(record.id) }
        }
    }
}

private val canBeTriedAgain = setOf(DictationRecord.Status.TRANSCRIBE_FAILED, DictationRecord.Status.PENDING, DictationRecord.Status.RAW_ONLY)

/** What was typed, or else what was heard. */
private fun textOf(record: DictationRecord): String? = record.cleaned?.ifEmpty { null } ?: record.raw?.ifEmpty { null }

private fun whyNone(record: DictationRecord): String = when (record.status) {
    DictationRecord.Status.RECORDING -> Strings.History.recording
    DictationRecord.Status.PENDING -> Strings.History.pending
    DictationRecord.Status.TRANSCRIBE_FAILED -> record.lastError?.let(Strings.History::failedWhy) ?: Strings.History.failed
    DictationRecord.Status.RAW_ONLY, DictationRecord.Status.DONE -> Strings.History.noText
    DictationRecord.Status.EMPTY -> Strings.History.nothingHeard
}
