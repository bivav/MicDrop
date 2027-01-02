package com.bivav.micdrop.wear

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.inputmethod.InputMethodManager
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.bivav.micdrop.core.generated.Design
import com.bivav.micdrop.wear.generated.WearDesign
import com.bivav.micdrop.wear.generated.WearText

/** What the app on the watch shows, in order. See "The app on the watch" in `shared/features/wear.md`. */
enum class Step { ALLOW, TURN_ON, CHOOSE, READY, CHANGE }

/** [hears]: it may use the microphone. [isOn]: MicDrop is turned on in Keyboards. [isInUse]: it is the keyboard now. */
fun startSteps(hears: Boolean, isOn: Boolean, isInUse: Boolean): List<Step> = buildList {
    if (!hears) add(Step.ALLOW)
    when {
        !isOn -> add(Step.TURN_ON)
        !isInUse -> add(Step.CHOOSE)
        hears -> addAll(listOf(Step.READY, Step.CHANGE))
    }
}

/** What opens from the watch's apps: it asks for the microphone, to turn MicDrop on, and to choose it as the keyboard. */
class WatchStart : Activity() {
    private lateinit var list: LinearLayout

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val side = (resources.displayMetrics.widthPixels * 0.14f).toInt()
        list = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(side, (side * 1.6f).toInt(), side, side * 2)
        }
        setContentView(ScrollView(this).apply {
            setBackgroundColor(WearDesign.Color.background)
            addView(list)
        })
    }

    override fun onResume() {
        super.onResume()
        fill()
    }

    private fun fill() {
        list.removeAllViews()
        list.addView(text(WearText.Start.title, Design.Color.text.dark, WearDesign.Size.chipText + 3))
        val hears = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        val keyboards = getSystemService(InputMethodManager::class.java)
        val isOn = keyboards.enabledInputMethodList.any { it.packageName == packageName }
        val inUse = Settings.Secure.getString(contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD).orEmpty()
        val isInUse = inUse.substringBefore('/') == packageName
        for (step in startSteps(hears, isOn, isInUse)) when (step) {
            Step.ALLOW -> button(WearText.Start.allow) { requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 1) }
            Step.TURN_ON -> button(WearText.Start.turnOn) { openKeyboards() }
            Step.CHOOSE -> button(WearText.Start.choose) { pickKeyboard() }
            Step.READY -> list.addView(text(WearText.Start.ready, Design.Color.secondaryText.dark, WearDesign.Size.chipText))
            Step.CHANGE -> button(WearText.Start.change, isQuiet = true) { pickKeyboard() }
        }
    }

    private fun openKeyboards() = startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS))

    /** The watch's list of keyboards, to pick the one in use. Where a watch has none, its keyboard settings. */
    private fun pickKeyboard() {
        val keyboards = getSystemService(InputMethodManager::class.java)
        runCatching { keyboards.showInputMethodPicker() }.onFailure { openKeyboards() }
        picking = true
    }

    /** The list of keyboards is open over this screen: once it closes, whether it came back to MicDrop. */
    private var picking = false

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && picking) {
            picking = false
            fill()
        }
    }

    @Deprecated("Android asks for it")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        @Suppress("DEPRECATION")
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        fill()
    }

    private fun text(words: String, color: Int, size: Float) = TextView(this).apply {
        text = words
        setTextColor(color)
        gravity = Gravity.CENTER
        setTextSize(TypedValue.COMPLEX_UNIT_DIP, size)
        setPadding(0, 0, 0, dp(10f))
    }

    private fun button(words: String, isQuiet: Boolean = false, act: () -> Unit) {
        list.addView(text(words, if (isQuiet) Design.Color.text.dark else Design.Color.onAccent.dark, WearDesign.Size.chipText).apply {
            background = GradientDrawable().apply {
                cornerRadius = 1000f
                setColor(if (isQuiet) WearDesign.Color.chip else Design.Color.accent.dark)
            }
            setPadding(dp(14f), dp(10f), dp(14f), dp(10f))
            isClickable = true
            setOnClickListener { act() }
        }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(8f) })
    }

    private fun dp(value: Float) = (value * resources.displayMetrics.density).toInt()
}
