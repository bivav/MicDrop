package com.bivav.micdrop.app

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicSecureTextField
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.BasicAlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.SecureFlagPolicy
import com.bivav.micdrop.R
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings

private enum class Tab(val title: String, @param:DrawableRes val icon: Int) {
    HOME(Strings.Home.title, R.drawable.ic_home),
    HISTORY(Strings.History.title, R.drawable.ic_recent),
    SETTINGS(Strings.Settings.title, R.drawable.ic_settings),
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun AppScreens(model: AppModel, phone: PhoneSettings, voiceNote: String? = null, problem: String? = null, forgetProblem: () -> Unit = {}) {
    var tab by rememberSaveable { mutableStateOf(Tab.HOME) }
    var entersKey by rememberSaveable { mutableStateOf(false) }
    val enterKey = {
        model.forgetKeyMessage()
        entersKey = true
    }
    val version = LocalContext.current.run { remember { packageManager.getPackageInfo(packageName, 0).versionName.orEmpty() } }
    LaunchedEffect(voiceNote) {
        if (voiceNote != null) {
            tab = Tab.HISTORY
            entersKey = false
        }
    }
    if (problem != null) {
        AlertDialog(forgetProblem, { TextButton(forgetProblem) { Text(stringResource(android.R.string.ok)) } }, text = { Text(problem) },
            containerColor = Design.Color.card.shown)
    }
    val isWriting = WindowInsets.isImeVisible
    LaunchedEffect(isWriting) { if (!isWriting) model.readSettings() }
    Scaffold(
        bottomBar = {
            // On Home the light goes on under it.
            NavigationBar(containerColor = if (tab == Tab.HOME) Color.Transparent else Design.Color.card.shown, tonalElevation = 0.dp) {
                for (each in Tab.entries) {
                    NavigationBarItem(
                        selected = tab == each,
                        onClick = { tab = each },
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
            when (tab) {
                Tab.HOME -> HomeScreen(model.setup, model.settings.style, { style -> model.change { it.copy(style = style) } }, phone,
                    below = inside.calculateBottomPadding(), enterKey)
                Tab.HISTORY -> key(voiceNote) {
                    HistoryScreen(model.history, model.settings.keepsHistory, { isOn -> model.change { it.copy(keepsHistory = isOn) } },
                        HistoryActs(model.retrying, model::startRetrying, model::delete, model::clearHistory), opened = voiceNote)
                }
                Tab.SETTINGS -> SettingsScreen(model.settings, model::change, model.setup, version,
                    SettingsActs(enterKey, model::deleteKey, model::keepClipboard, model::clearHistory, model::clearClipboard, model::clearLearnedWords))
            }
        }
    }
    if (entersKey) KeyDialog(model::saveKey) { entersKey = false }
}

/** The key is only ever here, encrypted on the phone, and on its way to OpenAI. It can't be captured in a screenshot. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun KeyDialog(save: (String) -> Unit, close: () -> Unit) =
    BasicAlertDialog(close, properties = DialogProperties(securePolicy = SecureFlagPolicy.SecureOn)) { KeyForm(save, close) }

@Composable
fun KeyForm(save: (String) -> Unit, close: () -> Unit) {
    // Not rememberSaveable: Android would keep a copy of the key.
    val input = remember { TextFieldState() }
    fun end() {
        input.clearText()
        close()
    }
    Column(
        Modifier.widthIn(max = 320.dp).clip(RoundedCornerShape(30.dp)).background(Design.Color.card.shown).padding(20.dp), Arrangement.spacedBy(12.dp),
    ) {
        Text(Strings.KeyEntry.title, Modifier.semantics { heading() }, fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
        Text(Strings.KeyEntry.about, fontSize = 15.sp, lineHeight = 20.sp)
        BasicSecureTextField(
            input, Modifier.fillMaxWidth().semantics { contentDescription = Strings.KeyEntry.field },
            textStyle = TextStyle(color = Design.Color.text.shown, fontSize = 16.sp), cursorBrush = SolidColor(Design.Color.accent.shown),
            decorator = { field ->
                Box(Modifier.fillMaxWidth().clip(CircleShape).background(Design.Color.background.shown).heightIn(min = 48.dp).padding(horizontal = 16.dp), Alignment.CenterStart) {
                    if (input.text.isEmpty()) Text(Strings.KeyEntry.example, color = Design.Color.secondaryText.shown)
                    field()
                }
            },
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            FormButton(Strings.KeyEntry.cancel, Modifier.weight(1f), tap = ::end)
            FormButton(Strings.KeyEntry.save, Modifier.weight(1f), input.text.isNotBlank()) {
                save(input.text.toString())
                end()
            }
        }
    }
}

@Composable
private fun FormButton(name: String, modifier: Modifier, isEnabled: Boolean = true, tap: () -> Unit) = Box(
    modifier.clip(CircleShape).background(Design.Color.background.shown).clickable(isEnabled, role = Role.Button, onClick = tap)
        .alpha(if (isEnabled) 1f else Design.Opacity.disabledMic).heightIn(min = 48.dp).padding(horizontal = 12.dp),
    Alignment.Center,
) { Text(name, fontWeight = FontWeight.Medium) }
