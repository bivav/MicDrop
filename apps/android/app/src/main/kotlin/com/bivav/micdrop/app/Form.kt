package com.bivav.micdrop.app

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings

/** Asks for something in place: [fields], with Cancel and Save below. */
@Composable
fun Form(title: String, about: String, canSave: Boolean, save: () -> Unit, close: () -> Unit, fields: @Composable ColumnScope.() -> Unit) = Column(
    Modifier.widthIn(max = 320.dp).clip(RoundedCornerShape(30.dp)).background(Design.Color.card.shown).verticalScroll(rememberScrollState()).padding(20.dp),
    Arrangement.spacedBy(12.dp),
) {
    Text(title, Modifier.semantics { heading() }, fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
    Text(about, fontSize = 15.sp, lineHeight = 20.sp)
    fields()
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        FormButton(Strings.KeyEntry.cancel, Modifier.weight(1f), tap = close)
        FormButton(Strings.KeyEntry.save, Modifier.weight(1f), canSave) {
            save()
            close()
        }
    }
}

@Composable
private fun FormButton(name: String, modifier: Modifier, isEnabled: Boolean = true, tap: () -> Unit) = Box(
    modifier.clip(CircleShape).background(Design.Color.background.shown).clickable(isEnabled, role = Role.Button, onClick = tap)
        .alpha(if (isEnabled) 1f else Design.Opacity.disabledMic).heightIn(min = 48.dp).padding(horizontal = 12.dp),
    Alignment.Center,
) { Text(name, fontWeight = FontWeight.Medium) }

/** One field. With more [lines] it grows with its text, and then scrolls. */
@Composable
fun FormField(
    input: TextFieldState, name: String, modifier: Modifier = Modifier, lines: Int = 1, capitals: KeyboardCapitalization = KeyboardCapitalization.Sentences,
) = BasicTextField(
    input, modifier.fillMaxWidth().semantics { contentDescription = name },
    textStyle = TextStyle(color = Design.Color.text.shown, fontSize = 16.sp, lineHeight = 22.sp), cursorBrush = SolidColor(Design.Color.accent.shown),
    keyboardOptions = KeyboardOptions(capitals),
    lineLimits = if (lines == 1) TextFieldLineLimits.SingleLine else TextFieldLineLimits.MultiLine(maxHeightInLines = lines),
    decorator = { field -> FormBox(input, name, field) },
)

/** The round field itself, with [hint] while it is empty. */
@Composable
fun FormBox(input: TextFieldState, hint: String, field: @Composable () -> Unit) = Box(
    Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(Design.Color.background.shown).heightIn(min = 48.dp).padding(horizontal = 16.dp, vertical = 10.dp),
    Alignment.CenterStart,
) {
    if (input.text.isEmpty()) Text(hint, Modifier.clearAndSetSemantics {}, color = Design.Color.secondaryText.shown)
    field()
}
