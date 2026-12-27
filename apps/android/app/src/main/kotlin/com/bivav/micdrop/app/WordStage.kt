package com.bivav.micdrop.app

import android.os.Build
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.AnimationVector1D
import androidx.compose.animation.core.VectorConverter
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.withInfiniteAnimationFrameNanos
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import com.bivav.micdrop.core.WritingStyle
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.mochi.MochiView
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Around Mochi, in halves of its width from the middle of its head. In front of it, and smaller ones behind it. */
private class Spot(val x: Float, val y: Float, val depth: Float)

private val spots = listOf(
    Spot(-1.95f, -0.85f, 26f), Spot(1.75f, -0.95f, -14f), Spot(-2.05f, 1.35f, 20f), Spot(2.25f, 0.35f, 30f), Spot(0.35f, -1.75f, -20f),
    Spot(-0.85f, 2.35f, 14f), Spot(-2.55f, 0.25f, -12f),
)

/**
 * Mochi, and below it a sentence. Written another way, the words it keeps go to their new places, and those it leaves out rise and
 * float around Mochi as small pieces of glass, until they are needed again. The same as the iPhone's WordStage.swift.
 *
 * [air]: the part above the sentence. [size]: half of Mochi's width, [middle]: where its head is. [isShown]: the words are there;
 * during the setup they are not. [isAlone]: the sentence leaves its place to what is below, while the keyboard is open.
 */
@Composable
fun WordStage(
    style: WritingStyle, air: Dp, size: Dp, middle: Dp, isShown: Boolean, isAlone: Boolean, modifier: Modifier = Modifier,
    mochi: @Composable () -> Unit,
) = BoxWithConstraints(modifier.fillMaxWidth()) {
    val measurer = rememberTextMeasurer()
    val letter = TextStyle(fontSize = 28.sp, lineHeight = 34.sp, fontWeight = FontWeight.Bold)
    val wide = constraints.maxWidth.toFloat()
    val density = LocalDensity.current
    // Each word as wide as every style writes it. The tallest sentence keeps the place.
    val sizes = remember(measurer, density) { Sentence.words.map { word -> word.texts.mapValues { measurer.measure(it.value, letter).size } } }
    val high = sizes.maxOf { it.values.maxOf { size -> size.height } }.toFloat()
    val space = with(density) { 7.sp.toPx() }
    fun places(style: WritingStyle, room: Float): Map<Int, Offset> {
        val order = Sentence.words.indices.filter { style in Sentence.words[it].orders }.sortedBy { Sentence.words[it].orders[style] }
        return order.zip(lines(order.map { sizes[it].getValue(style).width.toFloat() }, space, high, wide, room)).toMap()
    }
    val room = remember(sizes, wide) {
        WritingStyle.entries.maxOf { places(it, 0f).values.map(Offset::y).distinct().size } * high
    }
    Box(Modifier.fillMaxWidth().height(air + if (isAlone) 0.dp else with(density) { room.toDp() })) {
        val head = with(density) { Offset(wide / 2 - 0.4f * size.toPx(), middle.toPx()) }
        val inSentence = places(style, room)
        mochi()
        Sentence.words.forEachIndexed { i, word ->
            val spot = spots[(word.spot ?: 0) % spots.size]
            val place = inSentence[i]
            val at = with(density) {
                if (place != null) place + Offset(0f, air.toPx())
                else Offset((head.x + spot.x * size.toPx()).coerceIn(42.dp.toPx(), wide - 42.dp.toPx()), head.y + spot.y * size.toPx())
            }
            FloatingWord(word.texts[style] ?: word.texts[WritingStyle.RAW].orEmpty(), letter, at, floats = place == null, spot.depth, isShown,
                late = i % 5 * 22L, Modifier.zIndex(if (place == null && spot.depth < 0) -1f else 1f))
        }
        // Read out as one sentence, not word by word.
        if (isShown) Box(Modifier.offset(y = air).fillMaxWidth().height(with(density) { room.toDp() }).semantics { contentDescription = style.example })
    }
}

/** One word: in the sentence, or on a small piece of glass in the air. [at]: its middle. */
@Composable
private fun FloatingWord(
    text: String, letter: TextStyle, at: Offset, floats: Boolean, depth: Float, isShown: Boolean, late: Long, modifier: Modifier,
) {
    val place = remember { Animatable(at, Offset.VectorConverter) }
    val float = remember { Animatable(if (floats) 1f else 0f) }
    val shown = remember { Animatable(if (isShown) 1f else 0f) }
    LaunchedEffect(at, floats) {
        if (place.targetValue != at || float.targetValue != (if (floats) 1f else 0f)) delay(late)
        launch { place.animateTo(at, spring(BOUNCE, STIFF)) }
        launch { float.animateTo(if (floats) 1f else 0f, spring(BOUNCE, STIFF)) }
    }
    LaunchedEffect(isShown) { shown.animateTo(if (isShown) 1f else 0f, spring(BOUNCE, STIFF)) }
    if (shown.value == 0f && !isShown) return
    val glass = Design.Color.stageGlass.shown
    val edge = Design.Color.stageGlassEdge.shown
    val small = 15.5f / 28 * if (depth < 0) 0.84f else 1f
    val isFar = floats && depth < 0 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
    Text(
        text,
        modifier.clearAndSetSemantics {}
            .wrapContentSize(Alignment.TopStart, unbounded = true)
            .depth((if (floats) depth else 5f).dp)
            .floating(if (floats) 5.dp else 0.dp, seconds = 4.4 + abs(depth) * 0.06, from = 55.0 + depth)
            .graphicsLayer {
                translationX = place.value.x - this.size.width / 2
                translationY = place.value.y - this.size.height / 2
                scaleX = (1 + (small - 1) * float.value) * (0.5f + 0.5f * shown.value)
                scaleY = scaleX
                alpha = shown.value.coerceIn(0f, 1f)
            }
            .drawBehind { glass(glass, edge, float) }
            .then(if (isFar) Modifier.blur(0.8.dp) else Modifier)
            .alpha(1 - 0.35f * float.value.coerceIn(0f, 1f)),
        style = letter, softWrap = false, maxLines = 1,
    )
}

/** Behind a word that floats: it grows out of the word. */
private fun androidx.compose.ui.graphics.drawscope.DrawScope.glass(
    glass: androidx.compose.ui.graphics.Color, edge: androidx.compose.ui.graphics.Color, float: Animatable<Float, AnimationVector1D>,
) {
    val much = float.value.coerceIn(0f, 1f)
    if (much == 0f) return
    val letter = 28.sp.toPx()
    val grown = 0.4f + 0.6f * much
    val size = Size((size.width + 2 * 0.62f * letter) * grown, (size.height + 2 * 0.28f * letter) * grown)
    val from = Offset((this.size.width - size.width) / 2, (this.size.height - size.height) / 2)
    drawRoundRect(glass.copy(alpha = glass.alpha * much), from, size, CornerRadius(size.height / 2))
    drawRoundRect(edge.copy(alpha = edge.alpha * much), from, size, CornerRadius(size.height / 2), Stroke(1.4.dp.toPx()))
}

private const val BOUNCE = 0.84f

/** 0.62 seconds. */
private const val STIFF = 103f

/** A round piece of glass, or with round ends. */
@Composable
fun Modifier.glass(shape: androidx.compose.ui.graphics.Shape = CircleShape): Modifier =
    background(Design.Color.stageGlass.shown, shape).border(0.8.dp, Design.Color.stageGlassEdge.shown, shape)

/** Slowly up and down, as if there were air under it. */
@Composable
fun Modifier.floating(far: Dp, seconds: Double, from: Double): Modifier {
    if (far == 0.dp || MochiView.isStill) return this
    var time by remember { mutableDoubleStateOf(0.0) }
    LaunchedEffect(Unit) { while (true) withInfiniteAnimationFrameNanos { time = it / 1e9 } }
    return graphicsLayer { translationY = far.toPx() * sin(time / seconds * 2 * PI + from).toFloat() }
}
