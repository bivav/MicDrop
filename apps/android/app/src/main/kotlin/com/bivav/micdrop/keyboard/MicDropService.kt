package com.bivav.micdrop.keyboard

import android.Manifest
import android.content.ClipboardManager
import android.content.pm.PackageManager
import android.inputmethodservice.InputMethodService
import android.media.AudioManager
import android.os.SystemClock
import android.view.HapticFeedbackConstants
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import androidx.core.view.WindowCompat
import com.bivav.micdrop.MicDropApplication
import com.bivav.micdrop.PersonalDictionary
import com.bivav.micdrop.app.MainActivity
import com.bivav.micdrop.core.generated.Design
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/** The keyboard, as Android sees it. What it does is in [KeyboardController], what it looks like in [KeyboardView]. */
class MicDropService : InputMethodService(), Feedback {
    private val app get() = application as MicDropApplication
    private var view: KeyboardView? = null
    private val controller by lazy {
        KeyboardController(
            Phone(
                directory = app.directory,
                kept = app.kept,
                recorder = app.recorder(this),
                feedback = this,
                client = app.client,
                words = app.words,
                hasKey = { app.vault.hasKey },
                hasMicrophone = { checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED },
                uptime = SystemClock::uptimeMillis,
                clipboard = app.clipboard,
                around = PhoneAround(this),
                shortcuts = PersonalDictionary(this).let { own -> { own.shortcuts() + app.contactNames.shortcuts() } },
            ),
            scope = app.scope, files = Dispatchers.IO, background = Dispatchers.Default,
        )
    }

    /** Android runs this service, and so tells it of copies, also while the keyboard isn't on the screen. */
    private val copied = ClipboardManager.OnPrimaryClipChangedListener { controller.clips.noticed() }

    override fun onCreate() {
        super.onCreate()
        getSystemService(ClipboardManager::class.java).addPrimaryClipChangedListener(copied)
        app.scope.launch(Dispatchers.Default) { app.emoji } // so that the emoji panel opens at once
    }

    /** Also called when the phone turns dark or on its side. */
    override fun onCreateInputView(): View = KeyboardView(
        this, controller, app.emoji::contains,
        switchKeyboard = { switchToNextInputMethod(false) },
        chooseKeyboard = { getSystemService(InputMethodManager::class.java).showInputMethodPicker() },
        openSettings = { startActivity(MainActivity.settings(this)) },
    ).also { view = it }

    /** The app stays visible above the keyboard, also when the phone is on its side. */
    override fun onEvaluateFullscreenMode() = false

    override fun onStartInputView(info: EditorInfo, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        controller.showGlobe(shouldOfferSwitchingToNextInputMethod())
        val connection = currentInputConnection?.let { ImeConnection(it, info, ::sendDownUpKeyEvents) }
        controller.openBox(connection, boxKind(info), restarting, info.initialSelStart, info.initialSelEnd)
    }

    override fun onFinishInputView(finishingInput: Boolean) {
        view?.cancelTouches()
        controller.closeBox()
        super.onFinishInputView(finishingInput)
    }

    /** Android's own bar below the keys takes their colour. */
    private fun colorNavigationBar() {
        val window = window?.window ?: return
        val look = Look(this)
        @Suppress("DEPRECATION") // newer versions of Android see through to the keyboard by themselves
        window.navigationBarColor = look.color(Design.Color.panel)
        WindowCompat.getInsetsController(window, window.decorView).isAppearanceLightNavigationBars = !look.isDark
    }

    override fun onWindowShown() {
        super.onWindowShown()
        view?.isShown(true)
        colorNavigationBar()
        controller.opened()
    }

    override fun onWindowHidden() {
        super.onWindowHidden()
        view?.isShown(false) // before the dictation ends, which lets Mochi fall
        controller.closed()
    }

    override fun onDestroy() {
        getSystemService(ClipboardManager::class.java).removePrimaryClipChangedListener(copied)
        controller.closed()
        super.onDestroy()
    }

    override fun onUpdateSelection(oldStart: Int, oldEnd: Int, start: Int, end: Int, candidatesStart: Int, candidatesEnd: Int) {
        super.onUpdateSelection(oldStart, oldEnd, start, end, candidatesStart, candidatesEnd)
        controller.cursorMoved(oldStart, start, end)
    }

    // Both follow the phone's own settings.

    override fun key() {
        getSystemService(AudioManager::class.java).playSoundEffect(AudioManager.FX_KEYPRESS_STANDARD)
        button()
    }

    override fun button() {
        view?.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
    }

    override fun thud(isFirst: Boolean) {
        view?.performHapticFeedback(if (isFirst) HapticFeedbackConstants.LONG_PRESS else HapticFeedbackConstants.CLOCK_TICK)
    }
}
