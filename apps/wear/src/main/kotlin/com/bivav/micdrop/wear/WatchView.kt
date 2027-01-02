package com.bivav.micdrop.wear

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.SpannableString
import android.text.Spanned
import android.text.TextPaint
import android.text.TextUtils
import android.text.style.ForegroundColorSpan
import android.util.TypedValue
import android.view.Choreographer
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.InputDevice
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.widget.TextView
import androidx.core.graphics.ColorUtils
import androidx.core.graphics.withScale
import androidx.core.graphics.withTranslation
import androidx.core.view.isVisible
import com.bivav.micdrop.LineDrawing
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import com.bivav.micdrop.core.generated.Strings
import com.bivav.micdrop.mochi.MochiDrop
import com.bivav.micdrop.mochi.MochiView
import com.bivav.micdrop.mochi.WaveMotion
import com.bivav.micdrop.wear.generated.WearDesign
import com.bivav.micdrop.wear.generated.WearText
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt
import com.bivav.micdrop.mochi.Look as MochiLook

/**
 * The keyboard on the round screen: Mochi on its floor, what is in the box above it, the words and the button below, and the
 * options a swipe away. See `shared/features/wear.md`.
 *
 * Everything is measured as on the screen of `size.screen` in `wear.json` (a 44 mm watch), and grows or shrinks with the real one;
 * texts half as much.
 */
@SuppressLint("ViewConstructor")
class WatchView(
    context: Context,
    private val dictation: WatchDictation,
    private val recorder: Recorder,
    /** What is in the box, before the cursor. */
    private val inBox: () -> String,
    private val done: () -> Unit,
    private val useKeys: () -> Unit,
) : ViewGroup(context), Choreographer.FrameCallback {
    private val density = resources.displayMetrics.density

    /** The real screen, of the one the sizes are for. */
    private var scale = 1f

    /** Pixels for a size in `wear.json`. */
    private fun px(size: Float) = size * density * scale
    private fun textPx(size: Float) = size * density * (1 - (1 - scale) / 2)

    private val floor = Floor()
    private val mochi = MochiView(context)
    private val preview = label(Design.Color.text.dark)
    private val badge = label(Design.Color.silkMiddle.dark).apply { typeface = Typeface.DEFAULT_BOLD }
    private val words = label(Design.Color.secondaryText.dark).apply { typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD) }
    private val button = EdgeButton()
    private val dial = Dial()
    private val options = DialPage()

    /** 0 on Mochi, 1 on the options, and on the way between. */
    private var page = 0f
    private var pageTo = 0f

    init {
        setBackgroundColor(WearDesign.Color.background)
        setWillNotDraw(false)
        isFocusable = true
        isFocusableInTouchMode = true
        descendantFocusability = FOCUS_BLOCK_DESCENDANTS // the bezel turns here
        mochi.importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        floor.importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        preview.maxLines = 2
        preview.gravity = Gravity.CENTER_HORIZONTAL or Gravity.BOTTOM
        words.gravity = Gravity.CENTER
        badge.background = GradientDrawable().apply {
            cornerRadius = 1000f
            setColor(WearDesign.Color.badge)
        }
        for (view in listOf(floor, mochi, preview, badge, words, button, options)) addView(view)
        button.setOnClickListener {
            when (dictation.state.value) {
                is State.Listening, is State.Kept -> dictation.cancel()
                else -> done()
            }
        }
        show(State.Idle)
    }

    private fun label(color: Int) = TextView(context).apply {
        setTextColor(color)
        includeFontPadding = false
    }

    // What is shown

    private var shownState: State = State.Idle

    /** The dictation is somewhere else now. */
    fun show(state: State) {
        val before = shownState
        shownState = state
        val now = MochiView.now()
        if (before is State.Listening && state is State.Writing) drop(now)
        if (before is State.Writing && state !is State.Writing && drop == null) seatedAt = now // it comes back
        if (before is State.Writing && state == State.Idle) newWordsAt = now
        refresh()
        wake()
    }

    /** Texts and the button, after a change in the box or the options too. */
    fun refresh() {
        val state = shownState
        val text = inBox()
        val fresh = MochiView.now() - newWordsAt < WearDesign.Time.newWords / 1000.0
        preview.text = when {
            text.isEmpty() -> dictation.language.value?.title ?: Strings.Settings.spokenLanguage
            fresh && dictation.canUndo -> highlighted(text)
            else -> tail(text)
        }
        preview.setTextColor(if (text.isEmpty()) Design.Color.secondaryText.dark else Design.Color.text.dark)
        if (fresh) postDelayed({ refresh() }, WearDesign.Time.newWords)
        badge.text = Strings.Level.raw
        badge.visibility = if ((state as? State.Listening)?.isRaw == true || (state as? State.Writing)?.isRaw == true) VISIBLE else GONE
        words.text = when (state) {
            State.Idle -> WearText.Keyboard.tapToTalk
            is State.Listening -> WearText.Keyboard.tapToFinish
            is State.Writing -> Strings.Voice.writing
            is State.Kept -> (if (state.why == Why.PHONE_AWAY) WearText.Keyboard.phoneAway else state.message.orEmpty()) + "\n" + WearText.Keyboard.tryAgain
        }
        contentDescription = words.text
        val stops = state is State.Listening || state is State.Kept
        button.visibility = if (stops || state == State.Idle && text.isNotEmpty()) VISIBLE else GONE
        button.look = if (stops) Look.STOP else Look.DONE
        button.contentDescription = if (stops) WearText.Keyboard.stop else WearText.Keyboard.done
        button.invalidate()
        options.refresh()
        requestLayout()
    }

    private fun tail(text: String) = if (text.length > TAIL) "…" + text.takeLast(TAIL) else text

    /** The words it just typed in pink, for a moment. */
    private fun highlighted(text: String): CharSequence {
        val shown = tail(text)
        val new = min(shown.length, dictation.lastTyped?.length ?: 0)
        return SpannableString(shown).apply {
            setSpan(ForegroundColorSpan(Design.Color.silkMiddle.dark), shown.length - new, shown.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
    }

    // Where everything is

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val side = MeasureSpec.getSize(widthMeasureSpec) // round: as high as it is wide
        setMeasuredDimension(side, side)
        val full = MeasureSpec.makeMeasureSpec(side, MeasureSpec.EXACTLY)
        for (view in listOf(floor, mochi, options)) view.measure(full, full)
        val wide = { share: Float -> MeasureSpec.makeMeasureSpec((side * share).toInt(), MeasureSpec.EXACTLY) }
        val loose = MeasureSpec.makeMeasureSpec(side, MeasureSpec.AT_MOST)
        preview.setTextSize(TypedValue.COMPLEX_UNIT_PX, textPx(WearDesign.Size.preview))
        words.setTextSize(TypedValue.COMPLEX_UNIT_PX, textPx(WearDesign.Size.text))
        badge.setTextSize(TypedValue.COMPLEX_UNIT_PX, textPx(WearDesign.Size.badgeText))
        badge.setPadding(px(9f).toInt(), px(3.5f).toInt(), px(9f).toInt(), px(3.5f).toInt())
        preview.measure(wide(0.56f), MeasureSpec.makeMeasureSpec(max(1, (side * (WearDesign.Size.mochiAt - WearDesign.Size.previewTop) - px(WearDesign.Size.mochi) * 1.1f).toInt()), MeasureSpec.EXACTLY))
        words.measure(wide(0.64f), loose)
        badge.measure(loose, loose)
        button.measure(full, MeasureSpec.makeMeasureSpec((side * (1 - WearDesign.Size.edgeButtonTop)).toInt(), MeasureSpec.EXACTLY))
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        scale = w / density / WearDesign.Size.screen
        requestLayout()
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val side = r - l
        for (view in listOf(floor, mochi, options)) view.layout(0, 0, side, side)
        fun centred(view: View, top: Int) = view.layout((side - view.measuredWidth) / 2, top, (side + view.measuredWidth) / 2, top + view.measuredHeight)
        centred(preview, (side * WearDesign.Size.previewTop).toInt())
        centred(badge, (side * 0.055f).toInt())
        val wordsTop = (side * WearDesign.Size.wordsAt - words.measuredHeight / 2f).toInt()
        val aboveButton = (side * WearDesign.Size.edgeButtonTop - px(WORDS_GAP) - words.measuredHeight).toInt()
        centred(words, if (button.isVisible) min(wordsTop, aboveButton) else wordsTop)
        button.layout(0, (side * WearDesign.Size.edgeButtonTop).toInt(), side, side)
        placePages()
    }

    private fun placePages() {
        val side = width.toFloat()
        for (view in listOf(floor, mochi, preview, badge, words, button)) view.translationX = -side * page
        options.translationX = side * (1 - page)
        invalidate()
    }

    /** Back to the app, with the same tick as a page turn. */
    fun leave() {
        performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        done()
    }

    /** The watch's back: from the options to Mochi. False on Mochi, where back leaves the keyboard. */
    fun back(): Boolean {
        if (pageTo == 0f) return false
        turnTo(0f)
        return true
    }

    /** Back on Mochi at once, as each time the keyboard comes up. */
    fun toMochi() {
        page = 0f
        pageTo = 0f
        turned = 0f
        dial.reset()
        options.refresh()
        placePages()
    }

    private fun turnTo(to: Float) {
        if (to == pageTo) return
        pageTo = to
        performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        if (to == 1f) {
            dial.reset()
            options.refresh()
        }
        wake()
    }

    /** The two dots at the right: which page it is on. */
    override fun dispatchDraw(canvas: Canvas) {
        super.dispatchDraw(canvas)
        val r = px(2.5f)
        val x = width * 0.95f - r
        for (i in 0..1) {
            dots.color = if ((i == 1) == (page > 0.5f)) Design.Color.text.dark else ColorUtils.setAlphaComponent(Design.Color.text.dark, 90)
            canvas.drawCircle(x, height / 2f + (i - 0.5f) * px(9f), r, dots)
        }
    }

    private val dots = Paint(Paint.ANTI_ALIAS_FLAG)

    // Touch: a tap talks, a hold is Raw, a swipe turns the page; the bezel turns it too

    private val slop = ViewConfiguration.get(context).scaledTouchSlop
    private var downX = 0f
    private var downY = 0f
    private var isDown = false
    private var moved = false
    private var held = false
    private var isPressedDown = false
    private val hold = Runnable {
        if (isDown && !moved && page == 0f) {
            held = true
            isPressedDown = false
            performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
            dictation.hold()
        }
    }

    override fun onInterceptTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = event.x
                downY = event.y
            }
            MotionEvent.ACTION_MOVE -> {
                val dx = abs(event.x - downX)
                if (dx > slop && dx > abs(event.y - downY)) return true.also { isDown = true; moved = true }
            }
        }
        return false
    }

    @SuppressLint("ClickableViewAccessibility") // performClick is called for a tap
    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = event.x
                downY = event.y
                isDown = true
                moved = false
                held = false
                if (page == 0f && shownState !is State.Writing) {
                    isPressedDown = true
                    if (shownState == State.Idle) postDelayed(hold, Design.Time.holdForRaw)
                    wake()
                }
            }
            MotionEvent.ACTION_MOVE -> {
                val dx = event.x - downX
                if (abs(dx) > slop || abs(event.y - downY) > slop) {
                    moved = true
                    isPressedDown = false
                    removeCallbacks(hold)
                }
                if (abs(dx) > px(40f) && isDown) {
                    isDown = false
                    when {
                        dx < 0 -> turnTo(1f)
                        pageTo == 1f -> turnTo(0f)
                        else -> leave() // Wear's back swipe: to the app
                    }
                }
            }
            MotionEvent.ACTION_UP -> {
                removeCallbacks(hold)
                isPressedDown = false
                if (isDown && !moved && !held && page == 0f) performClick()
                isDown = false
            }
            MotionEvent.ACTION_CANCEL -> {
                removeCallbacks(hold)
                isPressedDown = false
                isDown = false
            }
        }
        return true
    }

    override fun performClick(): Boolean {
        super.performClick()
        dictation.tap()
        return true
    }

    override fun onGenericMotionEvent(event: MotionEvent) = turned(event) || super.onGenericMotionEvent(event)

    /** The bezel, or the crown, turned. A keyboard doesn't have the focus, so [WatchKeyboard] hands it these first. */
    fun turned(event: MotionEvent): Boolean {
        if (event.action != MotionEvent.ACTION_SCROLL || !event.isFromSource(InputDevice.SOURCE_ROTARY_ENCODER)) return false
        val step = ViewConfiguration.get(context).scaledVerticalScrollFactor * STEP
        val turn = -event.getAxisValue(MotionEvent.AXIS_SCROLL) * ViewConfiguration.get(context).scaledVerticalScrollFactor
        if (turned * turn < 0) turned = 0f // the other way now
        turned += turn
        while (abs(turned) >= step) {
            val by = if (turned > 0) 1 else -1
            turned -= by * step
            when {
                pageTo == 0f -> if (by > 0) turnTo(1f)
                dial.turn(by) -> {
                    performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                    options.refresh()
                }
                else -> turnTo(0f)
            }
        }
        return true
    }

    /** How far the bezel has turned since the last step. */
    private var turned = 0f

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        requestFocus()
        seatedAt = MochiView.now()
        wake()
    }

    override fun onDetachedFromWindow() {
        sleep()
        super.onDetachedFromWindow()
    }

    override fun onWindowVisibilityChanged(visibility: Int) {
        super.onWindowVisibilityChanged(visibility)
        if (visibility == VISIBLE) wake() else sleep()
    }

    // Each picture, in the sizes of `wear.json`: the screen is `size.screen` across

    private val motion = WaveMotion()
    private var isMoving = false
    private var last = 0.0
    private var seatedAt = 0.0
    private var newWordsAt = -10.0
    private var drop: MochiDrop? = null
    private var droppedAt = 0.0

    /** The height of the floor it lands on. */
    private var landsAt = 0.0
    private var landed = 0
    private var awake = 0.0
    private var squash = 1.0
    private var live = 0.0
    private var lit = 1.0
    private var writes = 0.0
    private var isHidden = false

    // Where Mochi is, and its shadow
    private var mochiX = 0.0
    private var mochiY = 0.0
    private var shadowX = 0.0
    private var high = 0.0
    private var lying = 0.0
    private var seen = 0.0

    private val screen get() = WearDesign.Size.screen.toDouble()
    private val seatX get() = screen / 2
    private val seatY get() = screen * WearDesign.Size.mochiAt
    private val floorY get() = screen * WearDesign.Size.floorAt

    private fun wake() {
        if (isMoving || !isAttachedToWindow) return
        isMoving = true
        Choreographer.getInstance().postFrameCallback(this)
    }

    private fun sleep() {
        isMoving = false
        Choreographer.getInstance().removeFrameCallback(this)
    }

    private fun drop(now: Double) {
        if (MochiView.isStill || !mochi.isDrawn) return
        landsAt = floorY - WearDesign.Size.onFloor * WearDesign.Size.mochi / Design.Size.mochiDrop
        drop = MochiDrop(mochiX, mochiY, seatX + WearDesign.Size.roll, landsAt, firstLean = UPRIGHT)
        droppedAt = now
        landed = 0
    }

    override fun doFrame(nanos: Long) {
        if (!isMoving) return
        Choreographer.getInstance().postFrameCallback(this)
        val now = MochiView.now()
        val dt = (now - last).coerceIn(0.0, 0.05)
        last = now
        val state = shownState
        val listens = state is State.Listening
        motion.step(if (listens) recorder.level.toDouble() else 0.0, now)
        live += ((if (listens) 1.0 else 0.0) - live) * (1 - exp(-dt * 8))
        lit += ((if (drop != null || state !is State.Writing) 1.0 else 0.0) - lit) * (1 - exp(-dt * 8))
        writes += ((if (state is State.Writing && (drop == null || now - droppedAt > 0.6)) 1.0 else 0.0) - writes) * (1 - exp(-dt * 5))
        val step = (dt / 0.25).toFloat()
        val target = if (page < pageTo) min(pageTo, page + step) else max(pageTo, page - step)
        if (target != page) {
            page = target
            placePages()
        }
        pose(now, dt, state)
        floor.invalidate()
    }

    private fun pose(now: Double, dt: Double, state: State) {
        val unit = WearDesign.Size.mochi.toDouble()
        val drop = drop
        if (drop != null) {
            val since = now - droppedAt
            while (landed < drop.hits.size && drop.hits[landed].time <= since) {
                performHapticFeedback(if (landed == 0) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.CLOCK_TICK)
                landed++
            }
            val out = ((since - drop.end - STAYS_LYING) / FADES).coerceIn(0.0, 1.0)
            if (out >= 1) {
                this.drop = null
                seen = 0.0
                if (state !is State.Writing) seatedAt = now
                return
            }
            val at = drop.at(since)
            val size = unit * (1 - 0.25 * out)
            mochiX = at.x
            mochiY = at.y
            lying = ((UPRIGHT - at.lean) / (UPRIGHT - LYING)).coerceIn(0.0, 1.0)
            shadowX = at.x + size * 0.9 * lying
            high = max(0.0, landsAt - at.y)
            seen = min(1.0, since / 0.05) * (1 - out)
            draw(MochiLook(time = since.toFloat(), lean = at.lean.toFloat(), awake = max(0.0, 1 - since / 0.12).toFloat(), phase = motion.phase.toFloat(),
                gone = max(since, 0.001).toFloat(), opacity = seen.toFloat(), squash = at.squash.toFloat()), size)
            return
        }
        if (state is State.Writing) { // dropped and gone: it comes back once the text is in
            seen = 0.0
            if (!isHidden && mochi.pose(MochiLook(opacity = 0f), 0f, 0f, 1f, motion::level)) isHidden = true
            return
        }
        val still = MochiView.isStill
        val since = now - seatedAt
        // It comes in from above, asleep, with two small bounces.
        val fall = if (still) 0.0 else if (since < 0.12) -40 * (1 - (since / 0.12).pow(2)) else -9 * exp(-7 * (since - 0.12)) * abs(sin((since - 0.12) * 11))
        val opacity = if (still) 1.0 else min(1.0, since / 0.08)
        val every = WearDesign.Time.peek / 1000.0
        val p = (since - 2) % every
        val peek = if (!still && state == State.Idle && since > 2 && p < 1.3) sin(PI * min(1.0, p / 1.3)).pow(0.6) else 0.0
        val wanted = when (state) {
            is State.Listening -> 1.0
            is State.Kept -> 0.35
            else -> 0.55 * peek
        }
        awake = if (still) wanted else awake + (wanted - awake) * (1 - exp(-dt * 9))
        squash += ((if (isPressedDown) 0.9 else 1.0) - squash) * (1 - exp(-dt * 30))
        val level = motion.level(0.0)
        val time = if (still) 0.0 else now
        mochiX = seatX
        mochiY = seatY + fall
        shadowX = seatX + unit * 0.45
        high = max(0.0, -fall) + max(0.0, floorY - seatY - unit * 1.9)
        lying = 0.0
        seen = opacity
        val lean = if (still) UPRIGHT else UPRIGHT + 0.05 * sin(time * 1.3) * (1 - awake) + 0.08 * level * sin(motion.phase)
        draw(MochiLook(time = time.toFloat(), lean = lean.toFloat(), awake = awake.toFloat(), eyesX = (-0.3 * peek).toFloat(), eyesY = (0.8 * peek).toFloat(),
            phase = motion.phase.toFloat(), opacity = opacity.toFloat(), squash = squash.toFloat()), unit)
    }

    private fun draw(look: MochiLook, size: Double) {
        isHidden = false
        val k = density * scale
        mochi.pose(look, (mochiX * k).toFloat(), (mochiY * k).toFloat(), (size * k).toFloat(), motion::level)
    }

    /** Under Mochi: the spotlight, its shadow, its glow where it lands, and the light on the edge of the screen. */
    private inner class Floor : View(context) {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.BUTT
        }
        private val mic = LineDrawing(LineIcon.MIC, 2f)

        override fun onDraw(canvas: Canvas) {
            val k = density * scale
            canvas.withScale(k, k) { drawFloor(this) }
        }

        private fun drawFloor(canvas: Canvas) {
            val now = MochiView.now()
            val unit = WearDesign.Size.mochi
            val floor = floorY.toFloat()
            val level = motion.level(0.0).toFloat()
            val beam = unit * WearDesign.Size.beam * (1 + 0.35f * live.toFloat() * level)
            val spotX = (if (seen > 0) mochiX else seatX).toFloat()
            pool(canvas, spotX, floor, beam, beam * 0.2f, Design.Color.beam.dark, ((0.55 + 0.45 * live) * lit).toFloat())
            pool(canvas, spotX, floor, beam * 0.8f, beam * 0.16f, Design.Color.silkSoft.dark, ((0.10 + 0.35 * level) * live * lit).toFloat())
            if (seen > 0.01) {
                val away = 1 + high / 45
                val wide = unit * (1.05 + 1.2 * lying) * (1 + high / 160)
                pool(canvas, shadowX.toFloat(), floor + 1, wide.toFloat(), (unit * (0.2 + 0.05 * lying)).toFloat(), WearDesign.Color.shade, (seen / away).toFloat())
            }
            drop?.let { drop ->
                val since = now - droppedAt
                for (hit in drop.hits) {
                    val t = since - hit.time
                    val long = WearDesign.Time.glow / 1000.0
                    if (t < 0 || t > long) continue
                    val part = t / long
                    glow(canvas, hit.x.toFloat(), hit.y.toFloat(), (unit * (1.2 + WearDesign.Size.glow * (1 - (1 - part).pow(2.4)))).toFloat(),
                        (hit.power * min(1.0, t / 0.08) * (1 - part).pow(1.4)).toFloat())
                }
            }
            if (!mochi.isDrawn && shownState !is State.Writing) {
                val size = unit * 1.4f
                canvas.withTranslation(seatX.toFloat() - size / 2, seatY.toFloat() - size / 2) { mic.draw(this, size, Design.Color.silkDeep.dark) }
            }
            edge(canvas, now)
        }

        private fun edge(canvas: Canvas, now: Double) {
            val r = (screen / 2).toFloat()
            val around = r - WearDesign.Size.edge
            val level = motion.level(0.0)
            // While it listens: the edge glows in, as light behind the glass, further and brighter with the voice.
            if (live > 0.01) {
                val depth = (WearDesign.Size.glowIn + WearDesign.Size.glowInVoice * level).toFloat()
                glowIn(canvas, r, depth, (live * (0.15 + 0.75 * level) * WearDesign.Size.edgeVoice).toFloat())
            }
            line.color = Design.Color.voice.dark
            line.strokeWidth = 4f
            // Where it lands, the light runs round from the bottom.
            drop?.let { drop ->
                val since = now - droppedAt
                for (i in 0 until 120) {
                    val a = i / 120.0 * 2 * PI
                    val far = fromBottom(a) * around
                    var light = 0.0
                    for (hit in drop.hits) {
                        val s = since - hit.time
                        if (s > 0) light += 0.85 * hit.power * exp(-((s * 520 - far - (r - (hit.y - r))) / 40).pow(2) - far / 300)
                    }
                    if (light < 0.004) continue
                    line.alpha = (255 * min(1.0, light * WearDesign.Size.edgeLight)).toInt()
                    canvas.drawArc(r - around, r - around, r + around, r + around, Math.toDegrees(a).toFloat(), 3.1f, false, line)
                }
            }
            // While the phone writes: the light from the edge turns slowly round.
            if (writes > 0.01) {
                val head = (now % (WearDesign.Time.writingRound / 1000.0)) / (WearDesign.Time.writingRound / 1000.0) * 2 * PI
                glowIn(canvas, r, WearDesign.Size.glowInWriting, (writes * 0.7).toFloat(), head)
            }
        }

        private val glowPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private var glowShader: RadialGradient? = null
        private var glowDepth = 0f

        /** Pink light from the rim of the screen, [depth] in. All round, or brightest at [head] (radians, clockwise from the right). */
        private fun glowIn(canvas: Canvas, r: Float, depth: Float, alpha: Float, head: Double? = null) {
            if (alpha <= 0.004f) return
            if (glowShader == null || abs(depth - glowDepth) > 0.5f) {
                glowDepth = depth
                val color = Design.Color.silkMiddle.dark
                glowShader = RadialGradient(r, r, r, intArrayOf(ColorUtils.setAlphaComponent(color, 0), ColorUtils.setAlphaComponent(color, 0), color),
                    floatArrayOf(0f, ((r - depth) / r).coerceIn(0f, 1f), 1f), Shader.TileMode.CLAMP)
            }
            glowPaint.shader = glowShader
            if (head == null) {
                glowPaint.alpha = (255 * alpha.coerceAtMost(1f)).toInt()
                canvas.drawCircle(r, r, r, glowPaint)
                return
            }
            for (i in 0 until WEDGES) {
                val a = i * 2 * PI / WEDGES
                val off = abs(((a - head + PI * 3) % (2 * PI)) - PI)
                glowPaint.alpha = (255 * (alpha * (0.15 + 0.85 * exp(-(off / 0.9).pow(2)))).coerceAtMost(1.0)).toInt()
                canvas.drawArc(0f, 0f, 2 * r, 2 * r, Math.toDegrees(a).toFloat(), 360f / WEDGES + 0.6f, true, glowPaint)
            }
        }

        /** 0 at the bottom of the screen, π at the top, either way round. */
        private fun fromBottom(a: Double) = abs(((a - PI / 2 + PI * 3) % (2 * PI)) - PI)

        /** A soft oval of [color] that fades out to its edge. */
        private fun pool(canvas: Canvas, x: Float, y: Float, rx: Float, ry: Float, color: Int, alpha: Float) {
            if (alpha <= 0.005f || rx <= 0f) return
            paint.shader = RadialGradient(0f, 0f, rx, color, ColorUtils.setAlphaComponent(color, 0), Shader.TileMode.CLAMP)
            paint.alpha = (255 * alpha.coerceAtMost(1f)).toInt()
            canvas.withTranslation(x, y) { withScale(1f, ry / rx) { drawCircle(0f, 0f, rx, paint) } }
        }

        /** Mochi's glow as its own drawing makes it: brightest at its body, falling off softly, with no edge. */
        private fun glow(canvas: Canvas, x: Float, y: Float, radius: Float, alpha: Float) {
            if (alpha <= 0.005f) return
            val color = WearDesign.Color.glow
            val stops = FloatArray(9) { it / 8f }
            val colors = IntArray(9) {
                val strength = (exp(-3.2 * it / 8) - exp(-3.2)) / (1 - exp(-3.2))
                ColorUtils.setAlphaComponent(color, (android.graphics.Color.alpha(color) * strength).toInt())
            }
            paint.shader = RadialGradient(0f, 0f, radius, colors, stops, Shader.TileMode.CLAMP)
            paint.alpha = (255 * alpha.coerceAtMost(1f)).toInt()
            canvas.withTranslation(x, y) { withScale(1f, 0.8f) { drawCircle(0f, 0f, radius, paint) } }
        }
    }

    // What each option on the dial is, does, and says

    private val Option.icon get() = when (this) {
        Option.RAW -> LineIcon.AUDIO_LINES
        Option.LANGUAGE -> LineIcon.LANGUAGES
        Option.UNDO -> LineIcon.UNDO_2
        Option.DELETE_WORD -> LineIcon.DELETE
        Option.SPACE -> LineIcon.SPACE
        Option.USE_KEYS -> LineIcon.KEYBOARD
    }

    private fun title(option: Option) = when (option) {
        Option.RAW -> Strings.Level.raw
        Option.LANGUAGE -> WearText.Options.language
        Option.UNDO -> WearText.Options.undo
        Option.DELETE_WORD -> WearText.Options.deleteWord
        Option.SPACE -> WearText.Options.space
        Option.USE_KEYS -> WearText.Options.useKeys
    }

    /** What it will do, under its name. */
    private fun what(option: Option) = when (option) {
        Option.RAW -> if (dictation.isRaw.value) WearText.Options.on else WearText.Options.off
        Option.LANGUAGE -> dictation.language.value?.title ?: Strings.Settings.spokenLanguage
        Option.UNDO -> dictation.lastTyped?.let { "“${it.trim()}”" } ?: WearText.Options.nothingToUndo
        Option.DELETE_WORD -> inBox().trimEnd().substringAfterLast(' ').takeIf { it.isNotEmpty() }?.let { "“$it”" } ?: WearText.Options.nothingToUndo
        Option.SPACE -> ""
        Option.USE_KEYS -> WearText.Options.otherKeyboard
    }

    private fun isOn(option: Option) = option == Option.RAW && dictation.isRaw.value
    private fun canDo(option: Option) = when (option) {
        Option.UNDO -> dictation.canUndo
        Option.DELETE_WORD, Option.SPACE -> inBox().isNotEmpty()
        else -> true
    }

    /** The middle of [option] on the rim, in the screen's dp. */
    private fun spot(option: Option): Pair<Double, Double> {
        val a = angle(option) * PI / 180
        val out = screen * WearDesign.Size.dialAt
        return Pair(screen / 2 + out * cos(a), screen / 2 + out * sin(a))
    }

    private fun angle(option: Option) = -90.0 + option.ordinal * 360.0 / Option.entries.size

    private fun doIt(option: Option) {
        if (!canDo(option)) return
        performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        when (option) {
            Option.RAW -> dictation.isRaw.value = !dictation.isRaw.value
            Option.LANGUAGE -> dictation.nextLanguage()
            Option.UNDO -> dictation.undo()
            Option.DELETE_WORD -> dictation.deleteWord()
            Option.SPACE -> dictation.space()
            Option.USE_KEYS -> return useKeys()
        }
        refresh()
    }

    /**
     * Stop (✕) while it listens or keeps a recording, Done (✓) once there is text: Wear's edge button, rounded on top and following
     * the round screen below. It is as wide as the screen and only its shape is touched; a tap beside it is a tap on Mochi.
     */
    private enum class Look { STOP, DONE }

    private inner class EdgeButton : View(context) {
        var look = Look.STOP
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textAlign = Paint.Align.LEFT
            typeface = Typeface.DEFAULT_BOLD
        }
        private val shape = Path()
        private var stop = LineDrawing(LineIcon.X, 1f)
        private var check = LineDrawing(LineIcon.CHECK, 1f)

        init {
            isClickable = true
        }

        override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
            stop = LineDrawing(LineIcon.X, px(Design.Size.iconStroke))
            check = LineDrawing(LineIcon.CHECK, px(Design.Size.iconStroke))
            // In the screen's pixels, then moved up to this view, which starts at edgeButtonTop.
            val r = w / 2f
            val around = r - px(WearDesign.Size.edgeButtonGap)
            val half = px(WearDesign.Size.edgeButtonWide) / 2
            val round = px(WearDesign.Size.edgeButtonRound)
            val top = w * WearDesign.Size.edgeButtonTop
            val sideDown = r + sqrt(max(0f, around * around - half * half))
            shape.reset()
            shape.moveTo(r - half, top + round)
            shape.quadTo(r - half, top, r - half + round, top)
            shape.lineTo(r + half - round, top)
            shape.quadTo(r + half, top, r + half, top + round)
            shape.lineTo(r + half, sideDown)
            val sweep = Math.toDegrees(2.0 * asin((half / around).toDouble())).toFloat()
            shape.arcTo(r - around, r - around, r + around, r + around, 90f - sweep / 2, sweep, false)
            shape.close()
            shape.offset(0f, -top)
        }

        @SuppressLint("ClickableViewAccessibility") // the tap itself is View's: performClick, and the click listener
        override fun onTouchEvent(event: MotionEvent): Boolean {
            if (event.actionMasked == MotionEvent.ACTION_DOWN && abs(event.x - width / 2f) > px(WearDesign.Size.edgeButtonWide) / 2) return false
            return super.onTouchEvent(event)
        }

        override fun onDraw(canvas: Canvas) {
            val isWhite = look == Look.DONE
            paint.color = when {
                isWhite -> if (isPressed) ColorUtils.blendARGB(Design.Color.accent.dark, WearDesign.Color.chipPressed, 0.25f) else Design.Color.accent.dark
                isPressed -> WearDesign.Color.chipPressed
                else -> WearDesign.Color.chip
            }
            canvas.drawPath(shape, paint)
            val color = if (isWhite) Design.Color.onAccent.dark else Design.Color.text.dark
            val word = when (look) {
                Look.STOP -> WearText.Keyboard.stop
                Look.DONE -> WearText.Keyboard.done
            }
            ink.color = color
            ink.textSize = textPx(WearDesign.Size.text)
            val icon = px(WearDesign.Size.edgeButtonIcon)
            val gap = px(5f) // not in shared/design: the gap between ✕ and its word, as the playground has it
            val wide = icon + gap + ink.measureText(word)
            val middle = px(WearDesign.Size.edgeButtonRound) + px(2f) // not in shared/design: a little below the rounded top
            val left = (width - wide) / 2
            canvas.withTranslation(left, middle - icon / 2) { (if (look == Look.STOP) stop else check).draw(this, icon, color) }
            canvas.drawText(word, left + icon + gap, middle - (ink.descent() + ink.ascent()) / 2, ink)
        }

        override fun setPressed(pressed: Boolean) {
            super.setPressed(pressed)
            invalidate()
        }
    }

    /**
     * The options, as a dial: six icons round the rim, the bezel picks one (the pink arc), and the middle shows it big and does it.
     * See "Options" in `shared/features/wear.md`.
     */
    private inner class DialPage : View(context) {
        private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
        private val hub = Paint(Paint.ANTI_ALIAS_FLAG)
        private val name = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }
        private val note = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }
        private var icons = emptyMap<Option, LineDrawing>()
        private var bigIcons = emptyMap<Option, LineDrawing>()
        private var downX = 0f
        private var downY = 0f

        override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
            // This canvas is in the screen's dp already, so the line is too: as wide for its size as the phone's icons.
            icons = Option.entries.associateWith { LineDrawing(it.icon, Design.Size.iconStroke * WearDesign.Size.dialIcon / Design.Size.icon) }
            bigIcons = Option.entries.associateWith { LineDrawing(it.icon, Design.Size.iconStroke * WearDesign.Size.dialHubIcon / Design.Size.icon) }
        }

        fun refresh() {
            contentDescription = "${title(dial.picked)}, ${what(dial.picked)}"
            invalidate()
        }

        @SuppressLint("ClickableViewAccessibility") // performClick is called for a tap on the middle
        override fun onTouchEvent(event: MotionEvent): Boolean {
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = event.x
                    downY = event.y
                }
                MotionEvent.ACTION_UP -> {
                    if (abs(event.x - downX) > slop || abs(event.y - downY) > slop) return true
                    val k = density * scale
                    val x = event.x / k
                    val y = event.y / k
                    if (hypot(x - screen / 2, y - screen / 2) <= WearDesign.Size.dialHub / 2) return performClick()
                    val near = Option.entries.minBy { val (sx, sy) = spot(it); hypot(x - sx, y - sy) }
                    val (sx, sy) = spot(near)
                    if (hypot(x - sx, y - sy) < WearDesign.Size.dialIcon * 1.6) {
                        dial.pick(near)
                        performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                        refresh()
                    }
                }
            }
            return true
        }

        override fun performClick(): Boolean {
            super.performClick()
            doIt(dial.picked)
            return true
        }

        override fun onDraw(canvas: Canvas) {
            val k = density * scale
            canvas.withScale(k, k) { drawDial(this) }
        }

        private fun drawDial(canvas: Canvas) {
            val c = (screen / 2).toFloat()
            val around = c - WearDesign.Size.edge - 1
            ring.color = WearDesign.Color.dialRing
            ring.strokeWidth = 3f
            ring.strokeCap = Paint.Cap.BUTT
            canvas.drawCircle(c, c, around, ring)
            ring.color = Design.Color.silkMiddle.dark
            ring.strokeWidth = 4f
            ring.strokeCap = Paint.Cap.ROUND
            val half = WearDesign.Size.dialArc / 2
            canvas.drawArc(c - around, c - around, c + around, c + around, (angle(dial.picked) - half).toFloat(), WearDesign.Size.dialArc, false, ring)
            for (option in Option.entries) {
                val (x, y) = spot(option)
                val picked = option == dial.picked
                val size = WearDesign.Size.dialIcon * (if (picked) 1.18f else 1f)
                val color = when {
                    isOn(option) -> Design.Color.silkMiddle.dark
                    picked -> Design.Color.text.dark
                    else -> Design.Color.secondaryText.dark
                }
                canvas.withTranslation(x.toFloat() - size / 2, y.toFloat() - size / 2) {
                    icons[option]?.draw(this, size, color, if (canDo(option)) 1f else 0.35f)
                }
            }
            val picked = dial.picked
            val on = isOn(picked)
            val faint = if (canDo(picked)) 1f else 0.35f
            hub.color = if (on) WearDesign.Color.hubOn else WearDesign.Color.chip
            hub.alpha = (255 * faint).toInt()
            canvas.drawCircle(c, c, WearDesign.Size.dialHub / 2, hub)
            val icon = WearDesign.Size.dialHubIcon
            canvas.withTranslation(c - icon / 2, c - icon - 6f) {
                bigIcons[picked]?.draw(this, icon, if (on) Design.Color.silkMiddle.dark else Design.Color.text.dark, faint)
            }
            // Texts grow half as much as the rest: in the screen's dp here, so their pixels over this canvas's scale.
            name.textSize = textPx(WearDesign.Size.text) / (density * scale)
            name.color = Design.Color.text.dark
            name.alpha = (255 * faint).toInt()
            canvas.drawText(title(picked), c, c + 14f, name)
            note.textSize = textPx(WearDesign.Size.dialHubNote) / (density * scale)
            note.color = if (on) Design.Color.silkMiddle.dark else Design.Color.secondaryText.dark
            note.alpha = (255 * faint).toInt()
            val said = TextUtils.ellipsize(what(picked), TextPaint(note), WearDesign.Size.dialHub * 0.8f, TextUtils.TruncateAt.END).toString()
            canvas.drawText(said, c, c + 29f, note)
        }
    }

    private companion object {
        /** How it leans on its seat and as it starts to drop, and lying down, as MochiDrop has it. */
        const val UPRIGHT = 0.42
        const val LYING = -0.783

        /** Seconds. */
        const val STAYS_LYING = 0.35
        const val FADES = 0.28

        /** The last characters of the box that are shown. */
        const val TAIL = 40

        /** Of a scroll's turn: one click of the bezel, or a bit of the crown, is a step on the dial. */
        const val STEP = 0.9f

        /** Between the words and the edge button under them, in the dp of wear.json's screen. */
        const val WORDS_GAP = 3f

        /** The turning light is drawn in this many slices. */
        const val WEDGES = 48
    }
}
