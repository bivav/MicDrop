package com.bivav.micdrop.app

import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bivav.micdrop.R
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings

/** What is still to be set up. After that: how MicDrop writes, shown on one sentence, and a field to try it. */
@Composable
fun HomeScreen(setup: AppModel.Setup, style: WritingStyle, choose: (WritingStyle) -> Unit, phone: PhoneSettings, enterKey: () -> Unit) {
    if (!setup.isDone) return SetupScreen(setup, phone, enterKey)
    val focus = LocalFocusManager.current
    CardScreen(Strings.Home.title) {
        item { Motto() }
        item {
            Card(Strings.Home.stylePicker) {
                AnimatedContent(style, label = "") { shown ->
                    Column(Modifier.padding(16.dp), Arrangement.spacedBy(10.dp)) {
                        // As high as the longest, so that nothing below moves.
                        Text(shown.example, Modifier.heightIn(min = 90.dp), fontFamily = FontFamily.Serif, fontSize = 22.sp, lineHeight = 30.sp)
                        Note(shown.summary)
                    }
                }
                Choice(WritingStyle.entries, style, { it.title }, Modifier.padding(10.dp).semantics { contentDescription = Strings.Home.stylePicker }) {
                    focus.clearFocus() // the keyboard reads it when it opens
                    choose(it)
                }
            }
        }
        item {
            var words by rememberSaveable { mutableStateOf("") }
            Card { Field(words, { words = it }, hint = Strings.Home.tryField, name = Strings.Home.tryField) }
        }
    }
}

/** What each makes of the same words. */
private val WritingStyle.example: String
    get() = when (this) {
        WritingStyle.RAW -> Strings.Home.exampleSaid
        WritingStyle.BALANCED -> Strings.Home.exampleBalanced
        WritingStyle.POLISH -> Strings.Home.examplePolish
    }

@Composable
fun Motto() = Card {
    Row(Modifier.padding(16.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Image(painterResource(R.drawable.logo), contentDescription = null, Modifier.size(60.dp).clip(RoundedCornerShape(14.dp)))
        Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(Strings.App.name, fontSize = 22.sp, fontWeight = FontWeight.Bold)
            Text(Strings.App.motto, color = Design.Color.secondaryText.shown, fontSize = 15.sp, lineHeight = 20.sp)
        }
    }
}
