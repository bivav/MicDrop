package com.bivav.micdrop.app

import androidx.compose.foundation.layout.padding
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bivav.micdrop.core.Clip
import com.bivav.micdrop.core.ClipList
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings

/** What can be done with what was copied. [clear] leaves the favourites. */
class ClipActs(val keep: (Boolean) -> Unit, val setFavourite: (Clip, Boolean) -> Unit, val delete: (Clip) -> Unit, val clear: () -> Unit)

/** What was copied, the favourites first. A tap copies one again, a swipe to the left shows what else can be done with it. */
@Composable
fun ClipboardScreen(copies: ClipList, isKept: Boolean, canClear: Boolean, acts: ClipActs) {
    var asksToClear by rememberSaveable { mutableStateOf(false) }
    val swiped = remember { mutableStateOf<String?>(null) }
    val menu = @Composable {
        KeptMenu(Strings.Settings.clipboardSwitch, LineIcon.COPY, isKept, acts.keep, Strings.Settings.clearClipboard, canClear) { asksToClear = true }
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
                        Copy(clip, swiped, acts)
                    }
                }
            }
        }
        item { Note(Strings.Settings.clipboardHint(ClipList.MAX_RECENT), Modifier.padding(horizontal = 16.dp)) }
    }
    if (asksToClear) Question(Strings.Clipboard.clearQuestion, Strings.Settings.clear, acts.clear) { asksToClear = false }
}

/** One text, with the start of it when it is long. */
@Composable
private fun Copy(clip: Clip, swiped: MutableState<String?>, acts: ClipActs) {
    val context = LocalContext.current
    val copying = rememberCopying()
    val all = listOf(
        Act(Strings.History.share, LineIcon.SHARE) { share(context, clip.text) },
        if (clip.isFavourite) Act(Strings.Clipboard.unfavourite, LineIcon.STAR_OFF) { acts.setFavourite(clip, false) }
        else Act(Strings.Clipboard.favourite, LineIcon.STAR) { acts.setFavourite(clip, true) },
        Act(Strings.Clipboard.delete, LineIcon.TRASH_2, isDestructive = true) { acts.delete(clip) },
    )
    Swiped(clip.id, swiped, all, { copying.copy(clip.text) }, tapName = Strings.History.copy) {
        Text(clip.text.trim().take(300), maxLines = 3, overflow = TextOverflow.Ellipsis)
        val star = @Composable { Symbol(LineIcon.STAR, Design.Color.secondaryText.shown, Design.Size.iconSmall.dp, isChosen = true) }
        CopyNote(copying, inWords(clip.copiedAt), star.takeIf { clip.isFavourite })
    }
}
