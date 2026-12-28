package com.bivav.micdrop.app

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyItemScope
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bivav.micdrop.LineDrawing
import com.bivav.micdrop.core.ThemeColor
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings

/** "Black & White", from shared/design. */
@Composable
fun MicDropTheme(content: @Composable () -> Unit) {
    val text = Design.Color.text.shown
    val accent = Design.Color.accent.shown
    val onAccent = Design.Color.onAccent.shown
    val card = Design.Color.card.shown
    val background = Design.Color.background.shown
    val secondary = Design.Color.secondaryText.shown
    val base = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()
    val colors = base.copy(
        primary = accent, onPrimary = onAccent, background = background, onBackground = text, surface = background, onSurface = text,
        onSurfaceVariant = secondary, surfaceContainer = card, surfaceContainerHigh = card, outline = secondary,
        outlineVariant = secondary.copy(alpha = Design.Opacity.divider),
    )
    MaterialTheme(colors) {
        CompositionLocalProvider(
            LocalContentColor provides text, LocalTextStyle provides LocalTextStyle.current.copy(letterSpacing = 0.sp), content = content,
        )
    }
}

val ThemeColor.shown: Color @Composable get() = Color(if (isSystemInDarkTheme()) dark else light)

private val side = 16.dp

/** A screen of cards under a large title. [action] is at the top right. */
@Composable
fun CardScreen(title: String, action: (@Composable () -> Unit)? = null, cards: LazyListScope.() -> Unit) {
    Column(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).statusBarsPadding(), horizontalAlignment = Alignment.CenterHorizontally) {
        Row(Modifier.widthIn(max = WIDEST).fillMaxWidth().padding(horizontal = 4.dp).heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f).padding(horizontal = side).semantics { heading() }, fontWeight = FontWeight.Bold, fontSize = 32.sp)
            action?.invoke()
        }
        LazyColumn(
            Modifier.widthIn(max = WIDEST).fillMaxSize(), contentPadding = PaddingValues(start = side, end = side, top = 10.dp, bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp), content = cards,
        )
    }
}

private val WIDEST: Dp = 640.dp

/** While there is nothing on a page: why, and a [button] when something can be done about it. */
@Composable
fun LazyItemScope.EmptyPage(icon: LineIcon, title: String, text: String, button: String?, tap: () -> Unit) =
    Column(Modifier.fillParentMaxSize(), Arrangement.spacedBy(14.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
        Symbol(icon, Design.Color.secondaryText.shown, Design.Size.iconLarge.dp)
        Text(title, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        Text(text, color = Design.Color.secondaryText.shown, textAlign = TextAlign.Center)
        if (button != null) Button(tap) { Text(button) }
    }

/** The three dots of a page: whether what it shows is kept, and clearing it. */
@Composable
fun KeptMenu(title: String, icon: LineIcon, isKept: Boolean, keep: (Boolean) -> Unit, clearTitle: String, canClear: Boolean, clear: () -> Unit) = Box {
    var isOpen by remember { mutableStateOf(false) }
    IconButton({ isOpen = true }, Modifier.semantics { contentDescription = Strings.History.more }) { Symbol(LineIcon.ELLIPSIS, Design.Color.text.shown) }
    Dropdown(isOpen, { isOpen = false }) {
        MenuItem(title, if (isKept) LineIcon.CHECK else icon, Modifier.semantics { toggleableState = ToggleableState(isKept) }) {
            isOpen = false
            keep(!isKept)
        }
        Line()
        MenuItem(clearTitle, LineIcon.TRASH_2, isEnabled = canClear, isDestructive = true) {
            isOpen = false
            clear()
        }
    }
}

/** Rows on a card, with a note below. */
@Composable
fun Card(note: String? = null, noteColor: Color = MaterialTheme.colorScheme.onSurfaceVariant, rows: @Composable ColumnScope.() -> Unit) = Column {
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(Design.Color.card.shown), content = rows)
    if (note != null) Note(note, Modifier.padding(start = side, end = side, top = 7.dp), noteColor)
}

@Composable
fun Note(text: String, modifier: Modifier = Modifier, color: Color = MaterialTheme.colorScheme.onSurfaceVariant) =
    Text(text, modifier, color = color, fontSize = 13.sp, lineHeight = 18.sp)

@Composable
fun Line() = HorizontalDivider(Modifier.padding(start = side), color = MaterialTheme.colorScheme.outlineVariant)

/** One row of a card. */
@Composable
fun CardRow(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) = Column(
    modifier.fillMaxWidth().heightIn(min = 50.dp).padding(horizontal = side, vertical = 12.dp), Arrangement.spacedBy(4.dp, Alignment.CenterVertically),
    content = content,
)

/** One of a few, beside each other. The light behind the chosen one slides. */
@Composable
fun <T> Choice(name: String, all: List<T>, chosen: T, title: (T) -> String, choose: (T) -> Unit) = BoxWithConstraints(
    Modifier.fillMaxWidth().height(48.dp).background(Design.Color.stageTrack.shown, CircleShape).padding(2.dp).selectableGroup()
        .semantics { contentDescription = name },
) {
    val wide = maxWidth / all.size
    val x by animateDpAsState(wide * all.indexOf(chosen), moving(), label = "")
    Box(Modifier.offset { IntOffset(x.roundToPx(), 0) }.size(wide, maxHeight).shadow(1.dp, CircleShape).background(Design.Color.stageChosen.shown, CircleShape))
    Row {
        for (each in all) {
            Box(
                Modifier.weight(1f).fillMaxHeight().clip(CircleShape).selectable(each == chosen, role = Role.RadioButton) { choose(each) },
                Alignment.Center,
            ) { Text(title(each), fontSize = 14.sp, fontWeight = if (each == chosen) FontWeight.SemiBold else FontWeight.Medium) }
        }
    }
}

/** A field to write in, with [hint] while it is empty. */
@Composable
fun Field(
    text: String, change: (String) -> Unit, hint: String, name: String, modifier: Modifier = Modifier, isOneLine: Boolean = false,
    keys: KeyboardOptions = KeyboardOptions.Default, onKeys: KeyboardActions = KeyboardActions.Default,
) = BasicTextField(
    text, change, modifier.fillMaxWidth().semantics { contentDescription = name }, singleLine = isOneLine, keyboardOptions = keys, keyboardActions = onKeys,
    textStyle = TextStyle(color = Design.Color.text.shown, fontSize = 16.sp, lineHeight = 22.sp), cursorBrush = SolidColor(Design.Color.accent.shown),
    decorationBox = { field ->
        CardRow {
            Box {
                if (text.isEmpty()) Text(hint, Modifier.clearAndSetSemantics {}, color = Design.Color.secondaryText.shown)
                field()
            }
        }
    },
)

/** A row that says what is chosen, and opens [menu] with the rest. */
@Composable
fun MenuRow(title: String, chosen: String, isEnabled: Boolean = true, menu: @Composable ColumnScope.(close: () -> Unit) -> Unit) {
    var isOpen by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().clickable(isEnabled, role = Role.DropdownList) { isOpen = true }.heightIn(min = 50.dp).padding(start = side, end = 12.dp),
        Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
    ) {
        Text(title, Modifier.weight(1f))
        Box(contentAlignment = Alignment.CenterEnd) {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(chosen, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Symbol(LineIcon.CHEVRONS_UP_DOWN, MaterialTheme.colorScheme.onSurfaceVariant, Design.Size.iconSmall.dp)
            }
            Dropdown(isOpen, { isOpen = false }) { menu { isOpen = false } }
        }
    }
}

@Composable
fun Dropdown(isOpen: Boolean, close: () -> Unit, items: @Composable ColumnScope.() -> Unit) =
    DropdownMenu(isOpen, close, shape = RoundedCornerShape(18.dp), containerColor = Design.Color.card.shown, content = items)

/** [icon] and what it does. */
@Composable
fun MenuItem(text: String, icon: LineIcon?, modifier: Modifier = Modifier, isEnabled: Boolean = true, isDestructive: Boolean = false, tap: () -> Unit) {
    val color = if (isDestructive) MaterialTheme.colorScheme.error else Design.Color.text.shown
    val shown = if (isEnabled) color else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f)
    DropdownMenuItem({ Text(text, color = shown) }, tap, modifier, leadingIcon = icon?.let { { Symbol(it, shown) } }, enabled = isEnabled)
}

/** Asks before something is gone. */
@Composable
fun Question(title: String, yes: String, act: () -> Unit, close: () -> Unit) = AlertDialog(
    onDismissRequest = close,
    title = { Text(title, fontSize = 19.sp, fontWeight = FontWeight.SemiBold) },
    confirmButton = {
        TextButton({
            close()
            act()
        }) { Text(yes, color = MaterialTheme.colorScheme.error) }
    },
    dismissButton = { TextButton(close) { Text(Strings.KeyEntry.cancel) } },
    containerColor = Design.Color.card.shown,
)

/** A switch. */
@Composable
fun SwitchRow(title: String, isOn: Boolean, isEnabled: Boolean = true, turn: (Boolean) -> Unit) = Row(
    Modifier.toggleable(isOn, isEnabled, role = Role.Switch, onValueChange = turn).heightIn(min = 54.dp).padding(horizontal = side, vertical = 8.dp),
    Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
) {
    Text(title, Modifier.weight(1f), color = if (isEnabled) LocalContentColor.current else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f))
    Switch(isOn, onCheckedChange = null, Modifier.alpha(if (isEnabled) 1f else 0.5f), colors = SwitchDefaults.colors(
        checkedTrackColor = Design.Color.switchOn.shown, checkedThumbColor = Color.White, checkedBorderColor = Color.Transparent,
        uncheckedTrackColor = Design.Color.secondaryText.shown.copy(alpha = 0.35f), uncheckedThumbColor = Color.White, uncheckedBorderColor = Color.Transparent,
    ))
}

/** A row that does something. */
@Composable
fun ButtonRow(text: String, isEnabled: Boolean = true, isDestructive: Boolean = false, tap: () -> Unit) {
    CardRow(Modifier.clickable(enabled = isEnabled, role = Role.Button, onClick = tap)) {
        val color = if (isDestructive) MaterialTheme.colorScheme.error else LocalContentColor.current
        Text(text, color = if (isEnabled) color else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f), fontWeight = FontWeight.Medium)
    }
}

/** TalkBack reads the words beside it, not the picture. */
@Composable
fun Symbol(icon: LineIcon, color: Color, size: Dp = Design.Size.icon.dp, isChosen: Boolean = false, turned: Float = 0f) {
    val stroke = with(LocalDensity.current) { Design.Size.iconStroke.dp.toPx() }
    val turn by animateFloatAsState(turned, label = "")
    val drawing = remember(icon, isChosen, stroke) { LineDrawing(icon, stroke, isChosen) }
    Canvas(Modifier.size(size).rotate(turn)) { drawing.draw(drawContext.canvas.nativeCanvas, this.size.width, color.toArgb()) }
}
