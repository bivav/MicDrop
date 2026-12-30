package com.bivav.micdrop.app

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.icu.text.DateFormat
import android.icu.text.DisplayContext
import android.os.PersistableBundle
import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.collapse
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.expand
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import com.bivav.micdrop.AndroidClipboard
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings
import java.util.Date
import kotlin.math.roundToInt
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Something that can be done with a row. */
class Act(val name: String, val icon: LineIcon, val isDestructive: Boolean = false, val act: () -> Unit)

/**
 * A row with [acts] behind it on the right, as round pictures. Holding it shows [heldActs] with words. Only one row is swiped at a time.
 * [tapName] is what a tap does. Without one, it opens and closes the row.
 */
@Composable
fun Swiped(
    id: String, swiped: MutableState<String?>, acts: List<Act>, tap: (() -> Unit)?, isOpen: Boolean = false, tapName: String? = null,
    heldActs: List<Act> = acts, content: @Composable ColumnScope.() -> Unit,
) {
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
                    ) { Symbol(each.icon, if (each.isDestructive) MaterialTheme.colorScheme.onError else Design.Color.onAccent.shown) }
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
                    if (tapName != null || tap == null) return@semantics
                    if (isOpen) collapse { tap(); true } else expand { tap(); true }
                }
                .combinedClickable(role = Role.Button, onClickLabel = tapName, onLongClickLabel = Strings.History.more, onLongClick = { isHeld = true }) {
                    if (isSwiped) swiped.value = null else tap?.invoke()
                },
            content,
        )
        Dropdown(isHeld, { isHeld = false }) {
            for (each in heldActs) MenuItem(each.name, each.icon, isDestructive = each.isDestructive) {
                isHeld = false
                each.act()
            }
        }
    }
}

private val ACT = 44.dp
private val ACT_GAP = 8.dp

/** Copies, and says so for a moment. */
class Copying(private val context: Context, private val scope: CoroutineScope) {
    var isDone by mutableStateOf(false)
        private set
    private var ending: Job? = null

    fun copy(text: String) {
        copy(context, text)
        isDone = true
        ending?.cancel()
        ending = scope.launch {
            delay(1600)
            isDone = false
        }
    }
}

@Composable
fun rememberCopying(): Copying {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    return remember { Copying(context, scope) }
}

/** What is said about a row, small below it: "Copied" for a moment, else [note]. */
@Composable
fun CopyNote(copying: Copying, note: String, sign: (@Composable () -> Unit)? = null) =
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        if (copying.isDone) Symbol(LineIcon.CHECK, Design.Color.text.shown, Design.Size.iconSmall.dp) else sign?.invoke()
        if (copying.isDone) Note(Strings.History.copied, color = Design.Color.text.shown) else Note(note)
    }

/** When something was said or copied: today, yesterday, or the date, in the phone's language. */
@Composable
fun inWords(time: Long): String {
    val format = remember {
        DateFormat.getDateTimeInstance(DateFormat.RELATIVE_LONG, DateFormat.SHORT).apply { setContext(DisplayContext.CAPITALIZATION_FOR_STANDALONE) }
    }
    return format.format(Date(time))
}

/** Marked as private, so that Android doesn't show it as it copies, and MicDrop doesn't keep it once more. */
private fun copy(context: Context, text: String) {
    val clip = ClipData.newPlainText(Strings.App.name, text)
    clip.description.extras = PersistableBundle().apply { putBoolean(AndroidClipboard.IS_SENSITIVE, true) }
    context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
}

/** Android shows where it can go. */
fun share(context: Context, text: String) {
    val message = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
    context.startActivity(Intent.createChooser(message, null))
}
