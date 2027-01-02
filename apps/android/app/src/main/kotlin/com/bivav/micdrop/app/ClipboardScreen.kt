package com.bivav.micdrop.app

import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.BasicAlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bivav.micdrop.core.Clip
import com.bivav.micdrop.core.ClipList
import com.bivav.micdrop.core.SavedKind
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings

/** What can be done with what was copied. [copied] is told about one that was copied again. [save] is for one that is written here, with or without a name. [clear] leaves the favourites. */
class ClipActs(
    val keep: (Boolean) -> Unit, val copied: (Clip) -> Unit, val setFavourite: (Clip, Boolean) -> Unit, val setName: (Clip, String) -> Unit, val save: (text: String, name: String) -> Unit,
    val delete: (Clip) -> Unit, val clear: () -> Unit,
)

/** What was copied, the favourites first. A tap copies one again, a swipe to the left shows what else can be done with it. */
@Composable
fun ClipboardScreen(copies: ClipList, isKept: Boolean, canClear: Boolean, acts: ClipActs) {
    var asksToClear by rememberSaveable { mutableStateOf(false) }
    var isAdding by rememberSaveable { mutableStateOf(false) }
    var named by rememberSaveable { mutableStateOf<String?>(null) }
    val swiped = remember { mutableStateOf<String?>(null) }
    val menu = @Composable {
        IconButton({ isAdding = true }, Modifier.semantics { contentDescription = Strings.Clipboard.add }) { Symbol(LineIcon.PLUS, Design.Color.text.shown) }
        KeptMenu(Strings.Settings.clipboardSwitch, LineIcon.COPY, isKept, acts.keep, Strings.Settings.clearClipboard, canClear, Strings.Clipboard.keepingHint) { asksToClear = true }
    }
    CardScreen(Strings.Clipboard.title, menu) {
        if (copies.clips.isEmpty()) {
            item {
                EmptyPage(
                    LineIcon.COPY, if (isKept) Strings.Clipboard.emptyTitle else Strings.Clipboard.off,
                    if (isKept) Strings.Clipboard.empty else Strings.Clipboard.offHint, Strings.Clipboard.turnOn.takeIf { !isKept },
                ) { acts.keep(true) }
            }
            return@CardScreen
        }
        if (!isKept) item { Card(note = Strings.Clipboard.offNote) { SwitchRow(Strings.Settings.clipboardSwitch, false, turn = acts.keep) } }
        for (clips in listOf(copies.favourites, copies.recent)) if (clips.isNotEmpty()) item {
            Card {
                clips.forEachIndexed { i, clip ->
                    key(clip.id) {
                        if (i > 0) Line()
                        Copy(clip, swiped, acts) { named = clip.id }
                    }
                }
            }
        }
    }
    if (asksToClear) Question(Strings.Clipboard.clearQuestion, Strings.Settings.clear, acts.clear) { asksToClear = false }
    if (isAdding) Adding(acts.save) { isAdding = false }
    copies.clips.find { it.id == named }?.let { clip -> Naming(clip, { acts.setName(clip, it) }) { named = null } }
}

/** A new text, with or without a name. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Adding(save: (String, String) -> Unit, close: () -> Unit) = BasicAlertDialog(close) { AddForm(save, close) }

/** [opensKeyboard]: false for pictures. */
@Composable
fun AddForm(save: (String, String) -> Unit, close: () -> Unit, opensKeyboard: Boolean = true) {
    val text = rememberTextFieldState()
    val name = rememberTextFieldState()
    Form(Strings.Clipboard.add, Strings.Clipboard.addHint, ClipList.isWorthKeeping(text.text.toString()), { save(text.text.toString(), name.text.toString()) }, close) {
        FormField(text, Strings.Clipboard.textField, if (opensKeyboard) Modifier.focusRequester(focused()) else Modifier, lines = 5)
        FormField(name, Strings.Clipboard.nameOptional)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Naming(clip: Clip, save: (String) -> Unit, close: () -> Unit) = BasicAlertDialog(close) {
    val name = rememberTextFieldState(clip.name.orEmpty())
    Form(Strings.Clipboard.nameTitle, clip.text.trim().take(100), canSave = true, { save(name.text.toString()) }, close) {
        FormField(name, Strings.Clipboard.nameField, Modifier.focusRequester(focused()))
    }
}

/** The keyboard is there at once. */
@Composable
internal fun focused(): FocusRequester {
    val focus = remember { FocusRequester() }
    LaunchedEffect(focus) { focus.requestFocus() }
    return focus
}

/** One text, with the start of it when it is long. */
@Composable
private fun Copy(clip: Clip, swiped: MutableState<String?>, acts: ClipActs, name: () -> Unit) {
    val context = LocalContext.current
    val copying = rememberCopying()
    val copy = Act(Strings.History.copy, LineIcon.COPY) {
        copying.copy(clip.text)
        acts.copied(clip)
    }
    val share = Act(Strings.History.share, LineIcon.SHARE) { share(context, clip.text) }
    val favourite = if (clip.isFavourite) Act(Strings.Clipboard.unfavourite, LineIcon.STAR_OFF) { acts.setFavourite(clip, false) }
        else Act(Strings.Clipboard.favourite, LineIcon.STAR) { acts.setFavourite(clip, true) }
    val delete = Act(Strings.Clipboard.delete, LineIcon.TRASH_2, isDestructive = true) { acts.delete(clip) }
    Swiped(
        clip.id, swiped, listOf(share, favourite, delete), copy.act, tapName = copy.name,
        heldActs = listOf(copy, share, Act(Strings.Clipboard.name, LineIcon.PENCIL, act = name), favourite, delete),
    ) {
        clip.name?.let { Text(it, fontWeight = FontWeight.SemiBold) }
        Text(clip.text.trim().take(300), maxLines = 3, overflow = TextOverflow.Ellipsis)
        val star = @Composable { Symbol(LineIcon.STAR, Design.Color.secondaryText.shown, Design.Size.iconSmall.dp, isChosen = true) }
        val kind = remember(clip.text) { SavedKind.of(clip.text) }.takeIf { clip.isFavourite } // so it is clear what can be asked for
        CopyNote(copying, listOfNotNull(kind?.title, inWords(clip.copiedAt)).joinToString(" · "), star.takeIf { clip.isFavourite })
    }
}
