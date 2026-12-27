package com.bivav.micdrop.app

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bivav.micdrop.R
import com.bivav.micdrop.core.ThemeColor
import com.bivav.micdrop.core.generated.Design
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

/** A screen of cards under a large title. [back] goes one step back; [action] is at the top right. */
@Composable
fun CardScreen(title: String, back: (() -> Unit)? = null, action: (@Composable () -> Unit)? = null, cards: LazyListScope.() -> Unit) {
    Column(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).statusBarsPadding(), horizontalAlignment = Alignment.CenterHorizontally) {
        Row(Modifier.widthIn(max = WIDEST).fillMaxWidth().padding(horizontal = 4.dp).heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
            if (back != null) {
                Box(Modifier.size(48.dp).clip(RoundedCornerShape(24.dp)).clickable(role = Role.Button, onClick = back), Alignment.Center) {
                    Icon(painterResource(R.drawable.ic_back), contentDescription = Strings.App.back, Modifier.size(22.dp))
                }
            }
            Text(
                title, Modifier.weight(1f).padding(horizontal = if (back == null) side else 4.dp).semantics { heading() },
                fontFamily = FontFamily.Serif, fontWeight = FontWeight.SemiBold, fontSize = if (back == null) 32.sp else 20.sp,
            )
            action?.invoke()
        }
        LazyColumn(
            Modifier.widthIn(max = WIDEST).fillMaxSize(), contentPadding = PaddingValues(start = side, end = side, top = 10.dp, bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(22.dp), content = cards,
        )
    }
}

private val WIDEST: Dp = 640.dp

/** Rows on a card, with a small title above it and a note below. */
@Composable
fun Card(title: String? = null, note: String? = null, rows: @Composable ColumnScope.() -> Unit) {
    Column {
        if (title != null) {
            Text(title, Modifier.padding(start = side, bottom = 7.dp).semantics { heading() }, color = MaterialTheme.colorScheme.onSurfaceVariant,
                fontSize = 14.sp, fontWeight = FontWeight.Medium)
        }
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(Design.Color.card.shown), content = rows)
        if (note != null) Note(note, Modifier.padding(start = side, end = side, top = 7.dp))
    }
}

@Composable
fun Note(text: String, modifier: Modifier = Modifier) =
    Text(text, modifier, color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 13.sp, lineHeight = 18.sp)

@Composable
fun Line() = HorizontalDivider(Modifier.padding(start = side), color = MaterialTheme.colorScheme.outlineVariant)

/** One row of a card. */
@Composable
fun CardRow(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) = Column(
    modifier.fillMaxWidth().heightIn(min = 50.dp).padding(horizontal = side, vertical = 12.dp), Arrangement.spacedBy(4.dp, Alignment.CenterVertically),
    content = content,
)

/** One of a few, side by side. */
@Composable
fun <T> Choice(all: List<T>, chosen: T, name: (T) -> String, modifier: Modifier = Modifier, choose: (T) -> Unit) = Row(
    modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Design.Color.background.shown).padding(3.dp).selectableGroup(),
) {
    for (each in all) {
        val isChosen = each == chosen
        Box(
            Modifier.weight(1f).clip(RoundedCornerShape(10.dp)).background(if (isChosen) Design.Color.accent.shown else Color.Transparent)
                .selectable(isChosen, role = Role.RadioButton) { choose(each) }.heightIn(min = 42.dp),
            Alignment.Center,
        ) {
            Text(name(each), color = if (isChosen) Design.Color.onAccent.shown else Design.Color.text.shown, fontSize = 14.sp, fontWeight = FontWeight.Medium)
        }
    }
}

/** A field to write in, with [hint] while it is empty. */
@Composable
fun Field(text: String, change: (String) -> Unit, hint: String, name: String, modifier: Modifier = Modifier, isOneLine: Boolean = false) = BasicTextField(
    text, change, modifier.fillMaxWidth().semantics { contentDescription = name }, singleLine = isOneLine,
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

/** A row that opens something: another screen, or more rows below it ([isOpen]). */
@Composable
fun OpenRow(text: String, isOpen: Boolean = false, tap: () -> Unit) = Row(
    Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = tap).heightIn(min = 50.dp).padding(start = side, end = 12.dp, top = 12.dp, bottom = 12.dp),
    verticalAlignment = Alignment.CenterVertically,
) {
    Text(text, Modifier.weight(1f))
    Box(Modifier.rotate(if (isOpen) 90f else 0f)) { Symbol(R.drawable.ic_next, MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f), 15.dp) }
}

/** A row that does something. */
@Composable
fun ButtonRow(text: String, isEnabled: Boolean = true, isDestructive: Boolean = false, tap: () -> Unit) {
    CardRow(Modifier.clickable(enabled = isEnabled, role = Role.Button, onClick = tap)) {
        val color = if (isDestructive) MaterialTheme.colorScheme.error else LocalContentColor.current
        Text(text, color = if (isEnabled) color else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f), fontWeight = FontWeight.Medium)
    }
}

@Composable
fun Symbol(@DrawableRes icon: Int, color: Color, size: Dp = 24.dp) = Icon(painterResource(icon), contentDescription = null, Modifier.size(size), tint = color)
