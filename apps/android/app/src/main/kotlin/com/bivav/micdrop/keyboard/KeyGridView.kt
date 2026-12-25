package com.bivav.micdrop.keyboard

import android.annotation.SuppressLint
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect as Bounds
import android.graphics.drawable.Drawable
import android.os.Bundle
import android.view.MotionEvent
import android.view.View
import android.view.accessibility.AccessibilityManager
import android.view.animation.AccelerateInterpolator
import android.view.animation.OvershootInterpolator
import androidx.core.view.ViewCompat
import androidx.core.view.accessibility.AccessibilityNodeInfoCompat
import androidx.customview.widget.ExploreByTouchHelper
import com.bivav.micdrop.R
import com.bivav.micdrop.core.Key
import com.bivav.micdrop.core.KeyTargeting
import com.bivav.micdrop.core.Layouts
import com.bivav.micdrop.core.Point
import com.bivav.micdrop.core.Rect
import com.bivav.micdrop.core.ShiftState
import com.bivav.micdrop.core.SwipeDetector
import com.bivav.micdrop.core.SwipeLayout
import com.bivav.micdrop.core.TouchRollover
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.Strings
import kotlin.math.hypot

/**
 * The keys: draws them and owns every touch on them.
 *
 * - Every finger maps to the key under it, or the nearest one, so gaps and margins never drop a tap.
 * - Letters, space, return and pages act when the finger lifts, on the key it is over then.
 * - A new finger makes the key still under an earlier one act first, so fast typing never drops or swaps letters
 *   ([TouchRollover]).
 * - Shift and delete act on press, after 30 ms, so that a swipe in from the edge of the screen that starts on them does
 *   nothing. Delete repeats until its finger lifts or another one lands.
 * - A finger that starts on a letter and quickly leaves it is swiping a word ([SwipeDetector]).
 */
@SuppressLint("ViewConstructor")
class KeyGridView(
    private val look: Look,
    private val controller: KeyboardController,
    private val feedback: Feedback,
    private val switchKeyboard: () -> Unit,
    private val chooseKeyboard: () -> Unit,
) : View(look.context) {
    private class Hold(val key: Key, val arm: Runnable)
    private class Swipe(val finger: Int, val detector: SwipeDetector) {
        val points = ArrayList<Point>()
        val times = ArrayList<Double>()
    }

    private val typing get() = controller.typing
    private var shown = controller.state.keys.value
    private var isSearching = false

    /** The keys type into a copied text. Return only starts a line there. */
    private var isEditing = false
    private var keys: List<Key> = emptyList()
    private var frames: List<Rect> = emptyList()

    /** What each key types, for [KeyTargeting]. */
    private var characters: List<String?> = emptyList()
    private val fingers = TouchRollover<Key>()

    /** Shift and delete that haven't acted yet, by finger. */
    private val arming = LinkedHashMap<Int, Hold>()
    private var swipe: Swipe? = null
    private var lastLetter: Double? = null

    /** 0: the keys are there. 1: they went into the mic. */
    private var melted = 0f

    init {
        contentDescription = null
        ViewCompat.setAccessibilityDelegate(this, Spoken())
        rebuild()
    }

    // Keys

    /** Shows the keyboard's state again. */
    fun refresh() {
        val now = controller.state.keys.value
        val searching = controller.state.screen.value == Screen.EMOJI_SEARCH
        val old = shown
        val changesKeys = now.page != old.page || now.showsGlobe != old.showsGlobe || searching != isSearching
        shown = now
        isSearching = searching
        isEditing = controller.state.draft.value != null
        if (changesKeys) rebuild()
        spoken.invalidateRoot()
        invalidate()
    }

    private val spoken get() = ViewCompat.getAccessibilityDelegate(this) as Spoken

    private fun rebuild() {
        var rows = Layouts.rows(shown.page).map { row -> if (shown.showsGlobe) row else row.filter { it != Key.Globe } }
        // The results of emoji search stand where the number row was.
        if (isSearching) rows = rows.drop(1)
        keys = rows.flatten()
        characters = keys.map { (it as? Key.Character)?.text }
        val top = topInset
        frames = if (width == 0) emptyList() else Layouts.frames(
            rows, shown.page, width.toFloat(), height - top, look.px(Design.Size.keyGapHorizontal), look.px(Design.Size.keyGapVertical),
        ).map { it.copy(top = it.top + top) }
    }

    /** Given up at the top while searching emoji. Touches there go to the results behind. */
    private val topInset get() = if (isSearching) height / Design.Size.keyRows else 0f

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) = rebuild()

    private fun keyAt(x: Float, y: Float): Key? {
        val point = Point(x, y)
        // A tap near the edge of a letter goes to the likelier one. Symbols: simply the nearest.
        val index = if (shown.page == 0) KeyTargeting.index(point, frames, characters, typing.textBeforeCursor.takeLast(1).lowercase())
        else KeyTargeting.nearest(point, frames)
        return index?.let(keys::get)
    }

    // Touches

    @SuppressLint("ClickableViewAccessibility") // TalkBack presses keys through Spoken
    override fun onTouchEvent(event: MotionEvent): Boolean {
        val i = event.actionIndex
        val finger = event.getPointerId(i)
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                if (event.y < topInset || melted > 0) return false
                cancelTouches() // whatever is left of a touch whose end never came
                down(finger, event.x, event.y, event.eventTime)
            }
            MotionEvent.ACTION_POINTER_DOWN -> down(finger, event.getX(i), event.getY(i), event.eventTime)
            MotionEvent.ACTION_MOVE -> for (p in 0 until event.pointerCount) move(event, p)
            MotionEvent.ACTION_POINTER_UP, MotionEvent.ACTION_UP -> {
                move(event, i)
                up(finger)
            }
            MotionEvent.ACTION_CANCEL -> cancelTouches()
        }
        invalidate()
        return true
    }

    private fun down(finger: Int, x: Float, y: Float, time: Long) {
        // A word being swiped is finished before anything else happens, then the keys still under other fingers, in order.
        endSwipe()
        fingers.flush().forEach(::act)
        for (held in arming.keys.toList()) arm(held)
        if (fingers.endHolds { it == Key.Backspace }.isNotEmpty()) typing.stopDeleting()
        // A key above may have opened the emoji panel.
        val key = keyAt(x, y).takeIf { isShown } ?: return
        feedback.key()
        if (key.isHeld) {
            fingers.begin(finger, key, TouchRollover.Mode.HOLD)
            val hold = Hold(key) { arm(finger) }
            arming[finger] = hold
            postDelayed(hold.arm, Design.Time.holdArming)
            return
        }
        fingers.begin(finger, key, TouchRollover.Mode.COMMIT_ON_RELEASE)
        if (key == Key.Globe) postDelayed(holdGlobe, 500)
        if (key.isLetter && typing.swiping.isPossible && !isExploring) {
            val seconds = time / 1000.0
            swipe = Swipe(finger, SwipeDetector(inKeys(x, y), seconds, lastLetter)).apply {
                points += inKeys(x, y)
                times += seconds
            }
        }
    }

    private fun move(event: MotionEvent, pointer: Int) {
        val finger = event.getPointerId(pointer)
        if (swipe?.finger == finger) {
            follow(event, pointer)
            if (swipe?.detector?.isSwipe == true) return
        }
        if (!fingers.isPending(finger)) return
        val key = keyAt(event.getX(pointer), event.getY(pointer)) ?: return
        if (!key.isHeld && key != Key.Globe && fingers.move(finger, key)) removeCallbacks(holdGlobe)
    }

    private fun up(finger: Int) {
        removeCallbacks(holdGlobe)
        if (swipe?.finger == finger) endSwipe()
        arm(finger) // quicker than 30 ms: it still counts
        when (val release = fingers.end(finger)) {
            is TouchRollover.Release.Commit -> act(release.key)
            is TouchRollover.Release.EndHold -> endHold(release.key)
            TouchRollover.Release.None -> Unit
        }
    }

    /** Drops every touch. Nothing is typed. */
    fun cancelTouches() {
        endSwipe(isCancelled = true)
        removeCallbacks(holdGlobe)
        for ((finger, hold) in arming) {
            removeCallbacks(hold.arm)
            fingers.cancel(finger) // it never acted, so there is nothing to end
        }
        arming.clear()
        fingers.cancelAll().forEach(::endHold)
        invalidate()
    }

    /** Shift or delete does what it does on press, unless it did already. */
    private fun arm(finger: Int) {
        val hold = arming.remove(finger) ?: return
        removeCallbacks(hold.arm)
        if (hold.key == Key.Backspace) typing.startDeleting()
        if (hold.key == Key.Shift) {
            typing.tapShift()
            typing.holdShift()
        }
    }

    private fun endHold(key: Key) {
        if (key == Key.Backspace) typing.stopDeleting()
        if (key == Key.Shift) typing.releaseShift(letterPressed = fingers.pendingKey?.isLetter == true)
    }

    private val holdGlobe = Runnable {
        fingers.flush()
        chooseKeyboard()
    }

    private fun act(key: Key) {
        when (key) {
            is Key.Character -> {
                typing.type(key.text)
                if (key.isLetter) lastLetter = android.os.SystemClock.uptimeMillis() / 1000.0
            }
            Key.Space -> typing.space()
            Key.Period -> typing.type(".")
            Key.Return -> controller.returnKey()
            is Key.Page -> typing.showPage(key.page)
            Key.Emoji -> controller.showEmoji()
            Key.Globe -> switchKeyboard()
            Key.Shift, Key.Backspace -> Unit
        }
    }

    private val Key.isLetter get() = this is Key.Character && text.length == 1 && text[0] in 'a'..'z'

    // Swiping

    private fun inKeys(x: Float, y: Float) = (width / 10f).let { Point(x / it, y / it) }

    /** Where the letters are, or null when one is missing. */
    private val swipeLayout: SwipeLayout?
        get() {
            val centers = ('a'..'z').mapNotNull { letter ->
                characters.indexOf(letter.toString()).takeIf { it >= 0 }?.let { inKeys(frames[it].centerX, frames[it].centerY) }
            }
            return if (centers.size == 26) SwipeLayout(centers) else null
        }

    private fun follow(event: MotionEvent, pointer: Int) {
        val swipe = swipe ?: return
        val wasSwipe = swipe.detector.isSwipe
        fun add(x: Float, y: Float, time: Long) {
            if (time / 1000.0 <= swipe.times.last()) return // the finger rests while another moves
            swipe.points += inKeys(x, y)
            swipe.times += time / 1000.0
            swipe.detector.move(swipe.points.last(), swipe.times.last())
        }
        for (h in 0 until event.historySize) add(event.getHistoricalX(pointer, h), event.getHistoricalY(pointer, h), event.getHistoricalEventTime(h))
        add(event.getX(pointer), event.getY(pointer), event.eventTime)
        if (!swipe.detector.isSwipe) return
        if (!wasSwipe) {
            val layout = swipeLayout
            if (!fingers.isPending(swipe.finger) || layout == null) {
                this.swipe = null
                return
            }
            fingers.cancel(swipe.finger) // no longer a tap
            typing.swiping.begin(layout)
        }
        typing.swiping.move(swipe.path())
    }

    private fun Swipe.path() = Swiping.Path(points.toList(), times.toList())

    private fun endSwipe(isCancelled: Boolean = false) {
        val swipe = swipe ?: return
        this.swipe = null
        if (!swipe.detector.isSwipe) return
        if (isCancelled) typing.swiping.cancel() else typing.swiping.end(swipe.path())
    }

    // Into the mic and back

    /** The keys shrink towards the mic and fade, the nearest first, or spring back out of it. */
    fun melt(isMelted: Boolean, moves: Boolean) {
        if (isMelted) cancelTouches()
        val target = if (isMelted) 1f else 0f
        melting?.cancel()
        if (!moves) {
            melted = target
            return invalidate()
        }
        if (!isMelted) melted = 0f // the keys type as soon as they start coming back
        val time = if (isMelted) Design.Time.melt + Design.Time.meltSpread else Design.Time.unmelt + Design.Time.unmeltSpread
        val total = time.toFloat()
        isUnmelting = !isMelted
        melting = android.animation.ValueAnimator.ofFloat(0f, total).apply {
            duration = time
            interpolator = null
            addUpdateListener {
                meltTime = it.animatedValue as Float
                melted = if (isMelted) maxOf(0.001f, meltTime / total) else 0f
                if (meltTime >= total) {
                    melted = target
                    melting = null
                }
                invalidate()
            }
            start()
        }
    }

    private var melting: android.animation.ValueAnimator? = null
    private var isUnmelting = false
    private var meltTime = 0f
    private val meltIn = AccelerateInterpolator()
    private val springOut = OvershootInterpolator(1.1f)

    /** How far [key] is into the mic: 0 in its place, 1 gone. */
    private fun melted(distance: Float): Float {
        if (melting == null) return melted
        val spread = if (isUnmelting) Design.Time.unmeltSpread else Design.Time.meltSpread
        val time = if (isUnmelting) Design.Time.unmelt else Design.Time.melt
        val progress = ((meltTime - spread * distance) / time).coerceIn(0f, 1f)
        return if (isUnmelting) 1 - springOut.getInterpolation(progress) else meltIn.getInterpolation(progress)
    }

    // Drawing

    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }
    private val trail = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = look.px(Design.Size.trail)
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
        color = look.color(Design.Color.accent, Design.Opacity.trail)
    }
    private val trailPath = Path()
    private val icons = HashMap<Pair<Int, Int>, Drawable>()
    private val corner = look.px(Design.Size.keyCorner)

    private enum class Fill { CHARACTER, SPECIAL, PRIMARY }
    private class Face(
        val text: String? = null, val icon: Int = 0, val isCharacter: Boolean = false, val fill: Fill = Fill.SPECIAL,
        val color: Int, val spoken: String,
    )

    private fun face(key: Key): Face {
        val ink = look.color(Design.Color.text)
        val onAccent = look.color(Design.Color.onAccent)
        return when (key) {
            is Key.Character -> {
                val letter = if (shown.page == 0 && shown.shift != ShiftState.OFF) key.text.uppercase() else key.text
                Face(letter, isCharacter = true, fill = Fill.CHARACTER, color = ink, spoken = letter)
            }
            Key.Shift -> when (shown.shift) {
                ShiftState.OFF -> Face(icon = R.drawable.ic_shift, color = ink, spoken = Strings.Key.shift)
                ShiftState.ONCE -> Face(icon = R.drawable.ic_shift_on, fill = Fill.PRIMARY, color = onAccent, spoken = Strings.Key.shift)
                ShiftState.LOCKED -> Face(icon = R.drawable.ic_shift_locked, fill = Fill.PRIMARY, color = onAccent, spoken = Strings.Key.shift)
            }
            Key.Backspace -> Face(icon = R.drawable.ic_delete, color = ink, spoken = Strings.Key.delete)
            is Key.Page -> Face(key.label, color = ink, spoken = key.label)
            Key.Globe -> Face(icon = R.drawable.ic_globe, color = ink, spoken = Strings.Key.nextKeyboard)
            Key.Emoji -> Face(icon = R.drawable.ic_emoji, color = ink, spoken = Strings.Key.emoji)
            Key.Space -> Face(Strings.Key.space, fill = Fill.CHARACTER, color = look.color(Design.Color.secondaryText), spoken = Strings.Key.space)
            Key.Period -> Face(".", isCharacter = true, fill = Fill.CHARACTER, color = ink, spoken = Strings.Key.period)
            Key.Return -> {
                val isPrimary = shown.returnIsPrimary && !isSearching && !isEditing
                Face(icon = R.drawable.ic_enter, fill = if (isPrimary) Fill.PRIMARY else Fill.SPECIAL, color = if (isPrimary) onAccent else ink,
                    spoken = if (isSearching) Strings.Key.backToEmoji else if (isEditing) Strings.Key.returnKey else shown.returnLabel)
            }
        }
    }

    override fun onDraw(canvas: Canvas) {
        if (melted == 1f && melting == null) return
        val pressed = fingers.pressedKeys
        val micX = width - look.px(30f)
        val micY = -look.px(Design.Size.strip) / 2
        val farthest = hypot(width.toFloat(), height.toFloat())
        for (i in frames.indices) {
            val frame = frames[i]
            val away = if (melting == null) 0f else melted(hypot(frame.centerX - micX, frame.centerY - micY) / farthest)
            if (away >= 1f) continue
            if (away == 0f) {
                draw(canvas, keys[i], frame, keys[i] in pressed)
                continue
            }
            val scale = 1 - 0.88f * away
            canvas.saveLayerAlpha(null, ((1 - away).coerceIn(0f, 1f) * 255).toInt())
            canvas.translate((micX - frame.centerX) * 0.6f * away, (micY - frame.centerY) * 0.6f * away)
            canvas.scale(scale, scale, frame.centerX, frame.centerY)
            draw(canvas, keys[i], frame, false)
            canvas.restore()
        }
        drawTrail(canvas)
        drawPopup(canvas)
    }

    private fun draw(canvas: Canvas, key: Key, at: Rect, isPressed: Boolean) {
        val face = face(key)
        val line = look.px(1f)
        fill.color = look.color(Design.Color.keyShadow)
        canvas.drawRoundRect(at.left, at.top + line, at.right, at.bottom + line, corner, corner, fill)
        fill.color = look.color(when (face.fill) {
            Fill.CHARACTER -> if (isPressed) Design.Color.keyPressed else Design.Color.key
            Fill.SPECIAL -> if (isPressed) Design.Color.specialKeyPressed else Design.Color.specialKey
            Fill.PRIMARY -> if (isPressed) Design.Color.accentPressed else Design.Color.accent
        })
        canvas.drawRoundRect(at.left, at.top, at.right, at.bottom, corner, corner, fill)
        if (look.isDark) {
            fill.color = look.color(Design.Color.keyHighlight)
            canvas.drawRect(at.left + corner / 2, at.top, at.right - corner / 2, at.top + line / 2, fill)
        }
        if (face.text != null) {
            text.color = face.color
            text.typeface = if (face.isCharacter) android.graphics.Typeface.SANS_SERIF else Look.medium
            text.textSize = look.px(if (face.isCharacter) Design.Size.keyText else Design.Size.keySpecialText)
            // Characters sit a touch above the centre.
            centered(canvas, face.text, at.centerX, at.centerY - if (face.isCharacter) line else 0f)
        } else {
            val size = look.px(Design.Size.keySymbol + 5) / 2 // the drawing has a margin
            val icon = icons.getOrPut(face.icon to face.color) { look.icon(face.icon, face.color) }
            icon.setBounds((at.centerX - size).toInt(), (at.centerY - size).toInt(), (at.centerX + size).toInt(), (at.centerY + size).toInt())
            icon.draw(canvas)
        }
    }

    private fun centered(canvas: Canvas, string: String, x: Float, y: Float) =
        canvas.drawText(string, x, y - (text.ascent() + text.descent()) / 2, text)

    /** The last third of a second of the swipe. */
    private fun drawTrail(canvas: Canvas) {
        val swipe = swipe?.takeIf { it.detector.isSwipe } ?: return
        val unit = width / 10f
        trailPath.rewind()
        val since = swipe.times.last() - Design.Time.trailLength / 1000.0
        for (i in swipe.points.indices) {
            if (swipe.times[i] < since) continue
            val point = swipe.points[i]
            if (trailPath.isEmpty) trailPath.moveTo(point.x * unit, point.y * unit) else trailPath.lineTo(point.x * unit, point.y * unit)
        }
        canvas.drawPath(trailPath, trail)
    }

    /** The letter under the finger, above it. Rises over the strip. */
    private fun drawPopup(canvas: Canvas) {
        val key = fingers.pendingKey as? Key.Character ?: return
        val frame = frames.getOrNull(keys.indexOf(key)) ?: return
        val height = look.px(Design.Size.popupHeight)
        val popupWidth = maxOf(frame.width + look.px(12f), look.px(40f))
        val left = (frame.centerX - popupWidth / 2).coerceIn(look.px(1f), width - popupWidth - look.px(1f))
        val top = frame.top - height - look.px(2f)
        val round = look.px(Design.Size.popupCorner)
        fill.color = look.color(Design.Color.popup)
        fill.setShadowLayer(look.px(if (look.isDark) 4f else 6f), 0f, look.px(1f), look.color(Design.Color.popupShadow))
        canvas.drawRoundRect(left, top, left + popupWidth, top + height, round, round, fill)
        fill.clearShadowLayer()
        text.color = look.color(Design.Color.text)
        text.typeface = android.graphics.Typeface.SANS_SERIF
        text.textSize = look.px(Design.Size.popupText)
        centered(canvas, face(key).text.orEmpty(), left + popupWidth / 2, top + height / 2)
    }

    // TalkBack

    private val isExploring get() = context.getSystemService(AccessibilityManager::class.java).isTouchExplorationEnabled

    override fun dispatchHoverEvent(event: MotionEvent) = spoken.dispatchHoverEvent(event) || super.dispatchHoverEvent(event)

    /** Every key as a button of its own. */
    private inner class Spoken : ExploreByTouchHelper(this) {
        override fun getVirtualViewAt(x: Float, y: Float): Int = KeyTargeting.nearest(Point(x, y), frames) ?: INVALID_ID

        override fun getVisibleVirtualViews(ids: MutableList<Int>) {
            if (melted < 1f) ids += frames.indices
        }

        override fun onPopulateNodeForVirtualView(id: Int, node: AccessibilityNodeInfoCompat) {
            val key = keys.getOrNull(id)
            node.contentDescription = key?.let { face(it).spoken }.orEmpty()
            node.className = android.widget.Button::class.java.name
            node.isTextEntryKey = true
            if (key == Key.Shift) {
                node.isCheckable = true
                node.setChecked(if (shown.shift == ShiftState.OFF) AccessibilityNodeInfoCompat.CHECKED_STATE_FALSE else AccessibilityNodeInfoCompat.CHECKED_STATE_TRUE)
            }
            node.addAction(AccessibilityNodeInfoCompat.ACTION_CLICK)
            val frame = frames.getOrNull(id)
            @Suppress("DEPRECATION") // what the helper asks for
            node.setBoundsInParent(if (frame == null) Bounds(0, 0, 1, 1) else Bounds(frame.left.toInt(), frame.top.toInt(), frame.right.toInt(), frame.bottom.toInt()))
        }

        override fun onPerformActionForVirtualView(id: Int, action: Int, arguments: Bundle?): Boolean {
            val key = keys.getOrNull(id)
            if (action != AccessibilityNodeInfoCompat.ACTION_CLICK || key == null) return false
            feedback.key()
            when (key) {
                Key.Backspace -> typing.backspace()
                Key.Shift -> typing.tapShift()
                else -> act(key)
            }
            return true
        }
    }
}
