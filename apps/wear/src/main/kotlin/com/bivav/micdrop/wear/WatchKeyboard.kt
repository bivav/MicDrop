package com.bivav.micdrop.wear

import android.inputmethodservice.InputMethodService
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/** MicDrop as the watch's keyboard: [WatchView] over the whole screen, typing into the box. See `shared/features/wear.md`. */
class WatchKeyboard : InputMethodService() {
    private val scope = MainScope()
    private lateinit var recorder: MicRecorder
    private lateinit var dictation: WatchDictation
    private var view: WatchView? = null
    private var watching: Job? = null

    /** Another box, or the same one afresh: what is written for the one before is not typed here. */
    private var boxId = 0

    private val box = object : Box {
        override val id get() = boxId
        override fun before() = currentInputConnection?.getTextBeforeCursor(BEFORE, 0)?.toString().orEmpty()
        override fun type(words: String) {
            currentInputConnection?.commitText(words, 1)
        }

        override fun delete(count: Int) {
            currentInputConnection?.deleteSurroundingText(count, 0)
        }
    }

    override fun onCreate() {
        super.onCreate()
        recorder = MicRecorder(this)
        dictation = WatchDictation(scope, recorder, PhoneWriter(this), box)
    }

    override fun onCreateInputView(): View {
        val view = WatchView(this, dictation, recorder, box::before, done = { requestHideSelf(0) }, useKeys = ::useKeys)
        this.view = view
        watching?.cancel()
        watching = scope.launch { dictation.state.collect { view.show(it) } }
        return view
    }

    override fun onStartInput(attribute: EditorInfo?, restarting: Boolean) {
        super.onStartInput(attribute, restarting)
        if (!restarting) boxId++
    }

    override fun onStartInputView(info: EditorInfo?, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        view?.refresh()
    }

    /** The bezel turns the keyboard's pages, not the app under it: the app would have it otherwise, as it has the focus. */
    override fun onGenericMotionEvent(event: MotionEvent): Boolean = view?.takeIf { it.isShown }?.turned(event) == true || super.onGenericMotionEvent(event)

    /** Each time it comes up, it is on Mochi: not on the options it was left on. */
    override fun onWindowShown() {
        super.onWindowShown()
        view?.toMochi()
    }

    /** The watch's back button: from the options to Mochi, and from Mochi to the app. */
    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        val view = view?.takeIf { it.isShown }
        if (keyCode != KeyEvent.KEYCODE_BACK || view == null) return super.onKeyDown(keyCode, event)
        if (!view.back()) view.leave()
        return true
    }

    /** Gone while it listens: that dictation is finished and written, not lost. */
    override fun onWindowHidden() {
        super.onWindowHidden()
        if (dictation.state.value is State.Listening) dictation.tap()
    }

    /** It is as big as the screen anyway, and the app's box shows what is typed. */
    override fun onEvaluateFullscreenMode() = false

    /** The watch's other keyboard, for typing. */
    private fun useKeys() {
        if (!switchToPreviousInputMethod()) getSystemService(InputMethodManager::class.java).showInputMethodPicker()
    }

    override fun onDestroy() {
        recorder.cancel()
        scope.cancel()
        super.onDestroy()
    }

    private companion object {
        /** Characters before the cursor it looks at. */
        const val BEFORE = 1000
    }
}
