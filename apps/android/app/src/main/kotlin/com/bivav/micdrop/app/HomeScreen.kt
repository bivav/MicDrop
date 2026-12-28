package com.bivav.micdrop.app

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.coerceIn
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.bivav.micdrop.core.WritingLanguage
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.mochi.MochiFriend

/** What setup asks for, in this order. */
enum class Step(val title: String, val icon: LineIcon) {
    KEYBOARD(Strings.Setup.keyboardTitle, LineIcon.KEYBOARD),
    CHOOSE(Strings.Setup.chooseKeyboard, LineIcon.GLOBE),
    MICROPHONE(Strings.Setup.microphone, LineIcon.MIC),
    KEY(Strings.Setup.keyTitle, LineIcon.KEY_ROUND),
}

/**
 * Mochi on its stage. Until everything is set up, the four steps float around it, and the next one is below. After that: how
 * MicDrop writes, shown on one sentence, and a field to try it. What floats has depth when the phone is turned ([Turning]).
 * The same as the iPhone's HomeView.swift. [below]: how much of the screen under the page the light fills too.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun HomeScreen(
    setup: AppModel.Setup, style: WritingStyle, choose: (WritingStyle) -> Unit, phone: PhoneSettings, writesIn: WritingLanguage? = null, below: Dp = 0.dp,
    enterKey: () -> Unit,
) = CompositionLocalProvider(LocalTurning provides rememberTurning()) {
    val step = setup.next
    val focus = LocalFocusManager.current
    var isWriting by remember { mutableStateOf(false) }
    // The keyboard takes half of the screen. Mochi is small then and the example is away, so the field is in view.
    val isTrying = isWriting && step == null
    // Android closes the keyboard with its back gesture, and leaves the field as it is.
    val isKeyboardOpen = WindowInsets.isImeVisible
    // While the page opens, Android 10 takes the bar at the bottom for a keyboard that closes. Only one that opened for the field counts.
    var isOpenForField by remember { mutableStateOf(false) }
    LaunchedEffect(isKeyboardOpen) {
        if (!isKeyboardOpen && isOpenForField) focus.clearFocus()
        isOpenForField = isKeyboardOpen && isWriting
    }
    val scroll = rememberScrollState()
    val isDragged by scroll.interactionSource.collectIsDraggedAsState()
    LaunchedEffect(isDragged) { if (isDragged) focus.clearFocus() }
    StageLight(below)
    BoxWithConstraints(Modifier.fillMaxSize(), Alignment.TopCenter) {
        val maxHeight = maxHeight - WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
        val full = (maxHeight * 0.54f).coerceIn(210.dp, 400.dp)
        val air by animateDpAsState(if (isTrying) (maxHeight - 290.dp).coerceIn(60.dp, 140.dp) else full, moving(), label = "")
        val size = air * 0.172f
        val middle = air * 0.41f
        Column(
            Modifier.verticalScroll(scroll).pointerInput(Unit) { detectTapGestures { focus.clearFocus() } } // anywhere beside the field
                .statusBarsPadding().heightIn(min = maxHeight).widthIn(max = 480.dp).padding(horizontal = 20.dp).padding(bottom = 16.dp),
            Arrangement.Center,
        ) {
            Box(Modifier.spotlight(size, middle + size * 3.05f)) {
                WordStage(style, air, size, middle, isShown = step == null && !isTrying, isAlone = isTrying) {
                    // Drawn as big as it gets, and made smaller: that costs nothing
                    Mochi(full * 0.172f, size / (full * 0.172f), middle, words = if (step == null) style else null)
                }
                Orbs(setup, step, size, middle)
                if (step != null) Explanation(setup, step, Modifier.align(Alignment.BottomCenter))
            }
            Spacer(Modifier.height(22.dp))
            Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
                if (step == null) {
                    Small(if (style == WritingStyle.RAW && writesIn != null) Strings.Settings.rawSummaryIn(writesIn.title) else style.summary, 15)
                    StylePicker(style) {
                        focus.clearFocus() // the keyboard reads it when it opens
                        choose(it)
                    }
                    TryField(isWriting) { isWriting = it }
                } else {
                    MainButton(step, setup, phone, enterKey)
                    if (step != Step.KEY) Small(Strings.Setup.privacy, 13) // that one says it itself
                }
            }
        }
    }
}

private fun <T> moving() = spring<T>(0.86f, 200f)

@Composable
private fun Small(text: String, size: Int) =
    Text(text, color = Design.Color.secondaryText.shown, fontSize = size.sp, lineHeight = (size + 5).sp, textAlign = TextAlign.Center)

/** How long Mochi says it. */
private val WritingStyle.seconds: Double
    get() = when (this) {
        WritingStyle.RAW -> 1.9
        WritingStyle.BALANCED -> 1.6
        WritingStyle.POLISH -> 1.1
    }

/** [size]: half of its width, before it is made smaller by [scale]. It says something whenever [words] changes. A tap drops it. */
@Composable
private fun Mochi(size: Dp, scale: Float, middle: Dp, words: WritingStyle?) = BoxWithConstraints(Modifier.fillMaxWidth()) {
    val turning = LocalTurning.current
    val density = LocalDensity.current
    var friend by remember { mutableStateOf<MochiFriend?>(null) }
    var said by remember { mutableStateOf(words) }
    LaunchedEffect(words) {
        if (said != null && words != null && said != words) friend?.say(words.seconds)
        said = words
    }
    val x = maxWidth / 2 - size * 0.4f * scale
    // Its shadow, its light and where it falls are all inside.
    AndroidView(
        { context ->
            MochiFriend(context).also {
                it.turned = { (turning?.x ?: 0f) to (turning?.y ?: 0f) }
                friend = it
            }
        },
        Modifier.wrapContentSize(Alignment.TopStart, unbounded = true).offset(x - size * LEFT, middle - size * ABOVE).depth(12.dp)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
                transformOrigin = TransformOrigin(LEFT / WIDE, ABOVE / HIGH)
            }.requiredSize(size * WIDE, size * HIGH).clearAndSetSemantics {},
    ) {
        with(density) {
            it.size = size.toPx()
            it.headX = it.size * LEFT
            it.headY = it.size * ABOVE
        }
    }
    Box(
        Modifier.offset(x - size * scale * 1.3f, middle - size * scale * 1.2f).size(size * scale * 3.6f, size * scale * 4f)
            .clickable(remember { MutableInteractionSource() }, indication = null, role = Role.Button) { friend?.drop() }
            .semantics {
                contentDescription = Strings.Home.mochi
                onClick(Strings.Home.mochiHint) {
                    friend?.drop()
                    true
                }
            },
    )
}

private const val LEFT = 2.7f
private const val ABOVE = 2.6f
private const val WIDE = 7.1f
private const val HIGH = 6.6f

// Setup

private class Place(val x: Float, val y: Float, val depth: Dp)

private val places = listOf(Place(-2.0f, -0.75f, 24.dp), Place(1.95f, -0.85f, 14.dp), Place(2.5f, 0.75f, 30.dp), Place(-1.75f, 1.35f, 18.dp))

/** The steps, floating around Mochi: done, next, and still to come. All set up, they fly into it. */
@Composable
private fun Orbs(setup: AppModel.Setup, step: Step?, size: Dp, middle: Dp) = BoxWithConstraints(Modifier.fillMaxWidth()) {
    val far by animateFloatAsState(if (step == null) 0f else 1f, spring(0.75f, 110f), label = "")
    if (far == 0f && step == null) return@BoxWithConstraints
    val across = maxWidth
    for (one in Step.entries) {
        val place = places[one.ordinal]
        val isNext = one == step
        val isDone = setup.isDone(one)
        val big by animateFloatAsState(if (step == null) 0.2f else if (isNext) 1.18f else if (isDone) 0.86f else 1f, spring(0.75f, 110f), label = "")
        Box(
            Modifier.offset {
                IntOffset((across / 2 - size * 0.4f + size * place.x * far - 26.dp).roundToPx(), (middle + size * place.y * far - 26.dp).roundToPx())
            }
                .depth(place.depth).floating(if (step == null) 0.dp else 5.dp, seconds = 4.6 + one.ordinal * 0.5, from = one.ordinal * 1.7)
                .scale(big).alpha(far.coerceIn(0f, 1f)).size(52.dp)
                .then(if (isNext) Modifier.background(Design.Color.accent.shown, CircleShape) else Modifier.glass())
                .semantics {
                    contentDescription = one.title
                    stateDescription = if (isDone) Strings.Setup.stepDone else Strings.Setup.stepToDo
                },
            Alignment.Center,
        ) {
            val color = if (isNext) Design.Color.onAccent else if (isDone) Design.Color.stepDone else Design.Color.secondaryText
            Symbol(if (isDone) LineIcon.CHECK else one.icon, animateColorAsState(color.shown, label = "").value, Design.Size.iconKey.dp)
        }
    }
}

@Composable
private fun Explanation(setup: AppModel.Setup, step: Step, modifier: Modifier) = AnimatedContent(
    step, modifier.depth(5.dp),
    transitionSpec = {
        val far = 160
        (slideInHorizontally(moving()) { far } + fadeIn()) togetherWith (slideOutHorizontally(moving()) { -far } + fadeOut())
    },
    contentAlignment = Alignment.BottomCenter, label = "",
) { shown ->
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
        Text(shown.title, Modifier.semantics { heading() }, fontSize = 28.sp, lineHeight = 34.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
        val text = when (shown) {
            Step.KEYBOARD -> Strings.Setup.keyboardText
            Step.CHOOSE -> Strings.Setup.chooseKeyboardHint
            Step.MICROPHONE -> if (setup.isMicrophoneBlocked) Strings.Setup.microphoneOffText else Strings.Setup.microphoneText
            Step.KEY -> if (setup.isCheckingKey) Strings.KeyEntry.checking else setup.keyMessage?.text ?: Strings.Setup.keyText
        }
        Text(text, color = Design.Color.secondaryText.shown, fontSize = 17.sp, lineHeight = 22.sp, textAlign = TextAlign.Center)
    }
}

/** What the next step needs. */
@Composable
private fun MainButton(step: Step, setup: AppModel.Setup, phone: PhoneSettings, enterKey: () -> Unit) {
    val isEnabled = step != Step.KEY || !setup.isCheckingKey
    Box(
        Modifier.fillMaxWidth().heightIn(min = 50.dp).alpha(if (isEnabled) 1f else Design.Opacity.disabledMic).clip(CircleShape)
            .background(Design.Color.accent.shown).clickable(isEnabled, role = Role.Button) {
                when (step) {
                    Step.KEYBOARD -> phone.turnOnKeyboard()
                    Step.CHOOSE -> phone.chooseKeyboard()
                    Step.MICROPHONE -> phone.allowMicrophone()
                    Step.KEY -> enterKey()
                }
            }.padding(horizontal = 20.dp, vertical = 13.dp),
        Alignment.Center,
    ) {
        val name = when (step) {
            Step.KEYBOARD -> Strings.Setup.openSettings
            Step.CHOOSE -> Strings.Setup.chooseKeyboard
            Step.MICROPHONE -> if (setup.isMicrophoneBlocked) Strings.Setup.openSettings else Strings.Setup.microphone
            Step.KEY -> Strings.Setup.addKey
        }
        Text(name, color = Design.Color.onAccent.shown, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    }
}

// How it writes

/** The three styles beside each other. The light behind the chosen one slides. */
@Composable
private fun StylePicker(chosen: WritingStyle, choose: (WritingStyle) -> Unit) = BoxWithConstraints(
    Modifier.fillMaxWidth().height(48.dp).background(Design.Color.stageTrack.shown, CircleShape).padding(2.dp).selectableGroup()
        .semantics { contentDescription = Strings.Home.stylePicker },
) {
    val wide = maxWidth / WritingStyle.entries.size
    val x by animateDpAsState(wide * chosen.ordinal, moving(), label = "")
    Box(Modifier.offset { androidx.compose.ui.unit.IntOffset(x.roundToPx(), 0) }.size(wide, maxHeight).shadow(1.dp, CircleShape).background(Design.Color.stageChosen.shown, CircleShape))
    Row {
        for (style in WritingStyle.entries) {
            Box(
                Modifier.weight(1f).fillMaxHeight().clip(CircleShape).selectable(style == chosen, role = Role.RadioButton) { choose(style) },
                Alignment.Center,
            ) { Text(style.title, fontSize = 14.sp, fontWeight = if (style == chosen) FontWeight.SemiBold else FontWeight.Medium) }
        }
    }
}

/** To try it at once. While someone writes in it, the keyboard can be closed beside it. */
@Composable
private fun TryField(isWriting: Boolean, change: (Boolean) -> Unit) = Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
    var words by rememberSaveable { mutableStateOf("") }
    val focus = LocalFocusManager.current
    BasicTextField(
        words, { words = it }, Modifier.weight(1f).onFocusChanged { change(it.isFocused) }.semantics { contentDescription = Strings.Home.tryField },
        maxLines = 4, textStyle = TextStyle(color = Design.Color.text.shown, fontSize = 17.sp, lineHeight = 22.sp),
        cursorBrush = SolidColor(Design.Color.accent.shown),
        decorationBox = { field ->
            Box(Modifier.fillMaxWidth().glass(RoundedCornerShape(26.dp)).heightIn(min = 52.dp).padding(horizontal = 20.dp, vertical = 15.dp)) {
                if (words.isEmpty()) {
                    Text(Strings.Home.tryField, Modifier.clearAndSetSemantics {}, color = Design.Color.secondaryText.shown.copy(alpha = 0.6f), fontSize = 17.sp, lineHeight = 22.sp)
                }
                field()
            }
        },
    )
    AnimatedVisibility(isWriting, enter = scaleIn(initialScale = 0.6f) + fadeIn(), exit = scaleOut(targetScale = 0.6f) + fadeOut()) {
        Box(
            Modifier.padding(start = 8.dp).size(52.dp).glass().clip(CircleShape).clickable(role = Role.Button) { focus.clearFocus() }
                .semantics { contentDescription = Strings.Home.hideKeyboard },
            Alignment.Center,
        ) { Symbol(LineIcon.KEYBOARD_OFF, Design.Color.text.shown, Design.Size.iconKey.dp) }
    }
}
