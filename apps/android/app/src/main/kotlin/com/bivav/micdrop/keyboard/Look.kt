package com.bivav.micdrop.keyboard

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.InsetDrawable
import android.os.SystemClock
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.Button
import android.widget.ImageView
import android.widget.TextView
import androidx.core.graphics.ColorUtils
import androidx.core.graphics.toColorInt
import androidx.core.view.ViewCompat
import com.bivav.micdrop.LineDrawable
import com.bivav.micdrop.core.ThemeColor
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.core.generated.LineIcon
import kotlin.math.roundToInt

/** The shared design (`Design`, from shared/design) on this screen: its colours, light or dark, and its sizes in pixels. */
class Look(val context: Context) {
    val isDark = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
    private val density = context.resources.displayMetrics.density

    fun color(color: ThemeColor, opacity: Float = 1f): Int = faded(if (isDark) color.dark else color.light, opacity)

    /** The keyboard's sizes are fixed, like its keys: it doesn't grow with the phone's text size. */
    fun px(dp: Float): Float = dp * density
    fun round(dp: Float): Int = px(dp).roundToInt()

    /** [size]: of its box. */
    fun icon(icon: LineIcon, color: Int, size: Float = Design.Size.icon, isChosen: Boolean = false): Drawable =
        LineDrawable(icon, round(size), px(Design.Size.iconStroke), color, isChosen)

    /** [margin]: above and below it, so that what can be tapped is taller than what is drawn. */
    fun pill(color: Int, margin: Float = 0f): Drawable {
        val shape = GradientDrawable().apply {
            cornerRadius = px(100f)
            setColor(color)
        }
        if (margin == 0f) return shape
        return object : InsetDrawable(shape, 0, round(margin), 0, round(margin)) {
            override fun getPadding(padding: Rect) = false // the view keeps its own
        }
    }

    fun rounded(color: Int, corner: Float): Drawable = GradientDrawable().apply {
        cornerRadius = px(corner)
        setColor(color)
    }

    /** The name of what stands in for the keys. */
    fun stripTitle(name: String) = TextView(context).apply {
        text = name
        setTextDp(Design.Size.suggestionText)
        typeface = semibold
        setTextColor(color(Design.Color.text))
        gravity = Gravity.CENTER_VERTICAL
        maxLines = 1
        ViewCompat.setAccessibilityHeading(this, true)
    }

    companion object {
        val medium: Typeface = Typeface.create(Typeface.SANS_SERIF, 500, false)
        val semibold: Typeface = Typeface.create(Typeface.SANS_SERIF, 600, false)

        fun faded(color: Int, opacity: Float) =
            if (opacity == 1f) color else ColorUtils.setAlphaComponent(color, (Color.alpha(color) * opacity).roundToInt())

        /** What can't be undone, as in the iPhone's own menus. */
        fun red(isDark: Boolean) = (if (isDark) "#FF4245" else "#FF383C").toColorInt() // not in shared/design: the iPhone's own red

        /** False when the user turned animations off. */
        val moves: Boolean get() = ValueAnimator.areAnimatorsEnabled()
    }
}

fun TextView.setTextDp(size: Float) = setTextSize(TypedValue.COMPLEX_UNIT_DIP, size)

/** What TalkBack says about a control after its name. */
fun View.setSpokenHint(hint: String) {
    accessibilityDelegate = object : View.AccessibilityDelegate() {
        override fun onInitializeAccessibilityNodeInfo(host: View, info: AccessibilityNodeInfo) {
            super.onInitializeAccessibilityNodeInfo(host, info)
            info.hintText = hint
        }
    }
}

fun View.isShown(shows: Boolean) {
    visibility = if (shows) View.VISIBLE else View.GONE
}

/** Text that can be tapped, and dims while pressed. */
@SuppressLint("ViewConstructor", "AppCompatCustomView")
class TextButton(context: Context, tap: () -> Unit) : TextView(context) {
    /** It gives in instead. */
    var isGlass = false

    init {
        gravity = Gravity.CENTER
        maxLines = 1
        ellipsize = TextUtils.TruncateAt.END
        setOnClickListener { tap() }
    }

    override fun getAccessibilityClassName(): CharSequence = Button::class.java.name

    override fun setPressed(pressed: Boolean) {
        if (isGlass && pressed != isPressed) givesIn(pressed)
        super.setPressed(pressed)
        if (!isGlass) alpha = if (pressed) 0.6f else 1f
    }
}

/**
 * An icon that is pressed: [press] as the finger lands, [hold] when it stays ([holdAfter] milliseconds), otherwise [tap]
 * when it lifts on it, with the time of that touch in uptime milliseconds, and [release] whenever it is over.
 */
@SuppressLint("ViewConstructor", "AppCompatCustomView")
class PressButton(
    context: Context,
    private val press: () -> Unit = {},
    private val release: () -> Unit = {},
    private val holdAfter: Long = 0,
    private val hold: (() -> Unit)? = null,
    private val tap: (Long) -> Unit = {},
) : ImageView(context) {
    private val presses = Presses(this, press, release, holdAfter, hold, tap)

    /** Made of glass: it gives in instead of getting paler. */
    var isGlass = false

    init {
        scaleType = ScaleType.CENTER_INSIDE
        isClickable = true
    }

    override fun getAccessibilityClassName(): CharSequence = Button::class.java.name

    @SuppressLint("ClickableViewAccessibility") // Presses calls performClick
    override fun onTouchEvent(event: MotionEvent) = presses.onTouch(event)

    override fun performClick(): Boolean {
        super.performClick()
        presses.click()
        return true
    }

    override fun setPressed(pressed: Boolean) {
        if (isGlass && pressed != isPressed) givesIn(pressed)
        super.setPressed(pressed)
        if (!isGlass) imageAlpha = if (pressed) 150 else 255
    }
}

/** Presses on one view. See [PressButton]. */
class Presses(
    private val view: View,
    private val press: () -> Unit,
    private val release: () -> Unit,
    private val holdAfter: Long,
    private val hold: (() -> Unit)?,
    private val tap: (Long) -> Unit,
) {
    private var isDown = false
    private var wasHeld = false
    private val holding = Runnable {
        wasHeld = true
        hold?.invoke()
    }

    fun onTouch(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                if (!view.isEnabled) return false
                isDown = true
                wasHeld = false
                view.isPressed = true
                press()
                if (hold != null) view.postDelayed(holding, holdAfter)
            }
            MotionEvent.ACTION_UP -> if (isDown) {
                val slop = view.height / 2f
                val isInside = event.x in -slop..view.width + slop && event.y in -slop..view.height + slop
                end()
                if (!wasHeld && isInside) {
                    touchedAt = event.eventTime
                    view.performClick()
                    touchedAt = null
                }
            }
            MotionEvent.ACTION_CANCEL -> end()
        }
        return true
    }

    /** While a finger's tap is told. Its press was told already. */
    private var touchedAt: Long? = null

    /** Also from TalkBack, which only clicks. */
    fun click() {
        if (!view.isEnabled) return
        val isFinger = touchedAt != null
        if (!isFinger) press()
        tap(touchedAt ?: SystemClock.uptimeMillis())
        if (!isFinger) release()
    }

    /** The view goes away under the finger. */
    fun end() {
        if (!isDown) return
        isDown = false
        view.isPressed = false
        view.removeCallbacks(holding)
        release()
    }
}
